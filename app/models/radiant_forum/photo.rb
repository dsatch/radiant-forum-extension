module RadiantForum
  # A picture as it's kept: no larger than the forum.attachment.picture_size
  # setting, without the place it was taken unless the
  # forum.attachment.keep_location? setting is on, and an iPhone's HEIC as a
  # JPEG. The original isn't kept (Dean, 28 December 2026).
  class Photo
    # A small file can open into a huge picture.
    MAX_PIXELS = 100_000_000
    QUALITY = 88
    SAVED_AS = { "image/jpeg" => ".jpg", "image/png" => ".png", "image/webp" => ".webp" }.freeze
    PHONES = %w[image/heic image/heif image/heic-sequence image/heif-sequence image/avif].freeze
    # Where a picture's place can be: the camera's GPS part, and two kinds of
    # notes that can name one.
    PLACES = /\A(exif-ifd3-|xmp-data\z|iptc-data\z)/

    def self.largest = Settings.number("forum.attachment.picture_size").to_i.then { _1.positive? ? _1 : nil }
    def self.keep_location? = Settings.on?("forum.attachment.keep_location?")

    # Whether the server's libvips can open a HEIC: some are built without
    # what it takes, and don't all say so. It's tried once, on a small one.
    def self.reads_heic?
      return @reads_heic if defined?(@reads_heic)

      @reads_heic = begin
        Vips::Image.new_from_file(Engine.root.join("lib/radiant_forum/sample.heic").to_s).avg.positive?
      rescue Vips::Error
        false
      end
    end

    def initialize(path, type, largest: self.class.largest)
      @path, @type, @largest = path.to_s, type, largest
    end

    def phone? = PHONES.include?(@type)

    # Whether it can be opened, and isn't too large to.
    def readable?
      image.width * image.height <= MAX_PIXELS
    rescue Vips::Error
      false
    end

    # The type and contents to keep, or nil if it's to be kept as it is.
    # Moving pictures are, as only their first would be left.
    def remade
      type = phone? ? "image/jpeg" : @type
      return unless SAVED_AS.key?(type) && !moving? && (phone? || too_large? || place_to_remove?)

      side = @largest || [image.width, image.height].max
      smaller = Vips::Image.thumbnail(@path, side, height: side, size: :down, export_profile: "srgb")
      options = { strip: !self.class.keep_location? }
      options[:Q] = QUALITY unless type == "image/png"
      smaller = smaller.flatten(background: 255) if type == "image/jpeg" && smaller.has_alpha?
      [type, smaller.write_to_buffer(SAVED_AS.fetch(type), **options)]
    end

    private

    def image = @image ||= Vips::Image.new_from_file(@path)
    def moving? = !phone? && image.get_fields.include?("n-pages") && image.get("n-pages") > 1
    def too_large? = !@largest.nil? && [image.width, image.height].max > @largest
    def place_to_remove? = !self.class.keep_location? && image.get_fields.any?(PLACES)
  end
end
