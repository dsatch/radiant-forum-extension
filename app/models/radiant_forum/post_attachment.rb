module RadiantForum
  # A file with a post. Active Storage keeps the file; its name, type and
  # size are also in the old columns.
  class PostAttachment < ActiveRecord::Base
    self.table_name = "post_attachments"

    # What the server can make thumbnails of.
    IMAGES = %w[image/jpeg image/pjpeg image/jpg image/gif image/png image/x-png image/webp].freeze
    SIZES = { "icon" => "24x24#", "thumbnail" => "100x100>" }.freeze
    RESIZE = { "#" => :resize_to_fill, "!" => :resize_to_fill, ">" => :resize_to_limit, "" => :resize_to_fit }.freeze
    # How long a pasted picture waits for its post. A draft that has it is
    # kept for a week.
    WAITING = 2.weeks
    MOST_WAITING = 100

    belongs_to :post, class_name: "RadiantForum::Post", inverse_of: :attachments, optional: true
    belongs_to :reader, class_name: "RadiantReader::Reader", optional: true
    has_one_attached :file

    attr_reader :upload

    # Pasted into a post that hasn't been saved.
    scope :waiting, -> { where(pasted: true, post_id: nil) }

    validate :check_upload
    before_create { self.position ||= self.class.where(post_id:).maximum(:position).to_i + 1 }

    def self.max_megabytes = Settings.number("forum.attachment.max_size")

    # The post's words name these pictures.
    def self.ids_in(html) = html.to_s.scan(%r{/post_attachments/(\d+)(?!\d)}).flatten.map(&:to_i).uniq

    # What was pasted into a post becomes its own once it's saved, and goes
    # when it's taken out of the words, unless another post shows it.
    def self.settle(post, reader)
      named = ids_in(post.body)
      waiting.where(id: named, reader_id: reader.id).order(:id).each do |attachment|
        attachment.update_columns(post_id: post.id, position: where(post_id: post.id).maximum(:position).to_i + 1)
      end
      where(post_id: post.id, pasted: true).where.not(id: named).each do |attachment|
        attachment.destroy! unless Post.where("body LIKE ?", "%/post_attachments/#{attachment.id}\"%").exists?
      end
    end

    # Those never posted.
    def self.tidy = waiting.where(created_at: ..WAITING.ago).destroy_all.size

    def self.content_types = Settings["forum.attachment.content_types"].to_s.split(/[,\s]+/).compact_blank

    # Each size's name and measurements: the two always made, and those in
    # Assets' old assets.additional_thumbnails setting (normal=640x640>).
    def self.sizes
      extra = Settings["assets.additional_thumbnails"].to_s.gsub(/\s+/, "").split(",").to_h { _1.split("=", 2) }
      SIZES.merge(extra.select { |_, size| size&.match?(/\A(\d+x\d*|x\d+)[#!>]?\z/) })
    end

    def upload=(io)
      return if io.blank?

      @upload = io
      path = io.respond_to?(:tempfile) ? io.tempfile.path : io.path
      name = io.respond_to?(:original_filename) ? io.original_filename : File.basename(io.path)
      self.file_file_name = name.gsub(/[^A-Za-z0-9.\-_]+/, "_") # as Paperclip did
      self.file_content_type = Marcel::MimeType.for(Pathname.new(path), name:)
      type, contents = remake(path)
      if contents
        self.file_file_name = "#{basename}#{Photo::SAVED_AS.fetch(type)}" unless type == file_content_type
        self.file_content_type = type
      end
      self.file_file_size = contents ? contents.bytesize : File.size(path)
      self.file_updated_at = Time.current
      return if upload_problem

      self.file = { io: contents ? StringIO.new(contents) : File.open(path, "rb"), filename: file_file_name, content_type: file_content_type,
                    identify: false, metadata: { identified: true, analyzed: true } }
    end

    def filename = file_file_name
    def basename = filename && File.basename(filename, ".*")
    def extension = File.extname(filename.to_s).delete_prefix(".").downcase
    def image? = IMAGES.include?(file_content_type)

    # The stored file, or an image's picture at one of the sizes, made the
    # first time it's asked for.
    def blob_for(size = nil)
      return unless file.attached?
      return file.blob if size.blank? || size == "original" || !image?

      measurements = self.class.sizes[size] or return
      width, height, how = measurements.match(/\A(\d*)x(\d*)([#!>]?)\z/).captures
      box = [width, height].map { _1.empty? ? nil : _1.to_i }
      changes = { (box.all? ? RESIZE.fetch(how) : :resize_to_limit) => box }
      changes[:format] = :png if SIZES.key?(size)
      file.blob.variant(changes).processed.image.blob
    end

    # Takes the place from a picture already here (see the clean_photos task).
    # Whether there was anything to take.
    def clean!
      return false unless image? && file.attached?

      type, contents = file.blob.open { |old| Photo.new(old.path, file.blob.content_type, largest: nil).remade }
      return false unless contents

      file.attach(io: StringIO.new(contents), filename: file_file_name, content_type: type,
                  identify: false, metadata: { identified: true, analyzed: true })
      update_columns(file_file_size: contents.bytesize)
      true
    end

    private

    # A picture made ready to keep. One that can't be opened is refused,
    # but for a HEIC on a server that can't open any: it's kept as a file,
    # unless it could say where it was taken.
    def remake(path)
      photo = Photo.new(path, file_content_type)
      return unless image? || photo.phone?

      return photo.remade if photo.readable?

      @unreadable = if image? || Photo.reads_heic? then :attachment_unreadable
                    elsif !Photo.keep_location? then :attachment_not_converted
                    end
      nil
    rescue Vips::Error
      @unreadable = :attachment_unreadable
      nil
    end

    def upload_problem
      return [@unreadable, {}] if @unreadable

      if self.class.max_megabytes && file_file_size > self.class.max_megabytes.megabytes
        [:attachment_too_big, { count: self.class.max_megabytes }]
      elsif self.class.content_types.any? && !self.class.content_types.include?(file_content_type)
        [:attachment_wrong_type, {}]
      end
    end

    def check_upload
      return errors.add(:upload, :blank) if new_record? && upload.nil?

      key, values = upload && upload_problem
      errors.add(:upload, key, filename:, **values) if key
    end
  end
end
