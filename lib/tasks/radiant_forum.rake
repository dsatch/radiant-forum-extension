namespace :radiant_forum do
  desc "Bring in the old site's attached files: rake 'radiant_forum:import_files[/path/to/old/post_attachments]'"
  task :import_files, [:folder] => :environment do |_task, args|
    abort "Give the old site's post_attachments folder." if args[:folder].blank?
    abort "There's no folder #{args[:folder]}." unless File.directory?(args[:folder])

    result = RadiantForum::FileImport.new(args[:folder]).run
    puts "#{result.imported.size} files brought in, #{result.already} already here, #{result.missing.size} missing."
    result.missing.each { |attachment| puts "Missing: attachment #{attachment.id}, #{attachment.filename}" }
  end
end

# For the site's cron job, once a day:
#
#   30 3 * * *  cd /path/to/site && bin/rails radiant_forum:tidy
namespace :radiant_forum do
  desc "Delete for good what moderators deleted a month ago, and pictures that were never posted"
  task tidy: :environment do
    adapter = ActiveJob::Base.queue_adapter
    adapter.immediate = true if adapter.respond_to?(:immediate=)
    count = RadiantForum::PostAttachment.tidy
    puts "Forum pictures never posted: #{count} deleted." if count.positive?
    count = RadiantForum::Removal.tidy
    puts "Forum posts and topics moderators had deleted: #{count} deleted for good." if count.positive?
  end

  desc "Take the place they were taken out of the pictures already here. This can't be undone."
  task clean_photos: :environment do
    abort "The setting to keep photos' locations is on, so none were changed." if RadiantForum::Photo.keep_location?

    adapter = ActiveJob::Base.queue_adapter
    adapter.immediate = true if adapter.respond_to?(:immediate=)
    cleaned, failed = 0, []
    RadiantForum::PostAttachment.where(file_content_type: RadiantForum::PostAttachment::IMAGES).find_each do |attachment|
      cleaned += 1 if attachment.clean!
    rescue Vips::Error, ActiveStorage::Error => e
      failed << "#{attachment.id}, #{attachment.filename}: #{e.message.lines.first&.strip}"
    end
    puts "#{cleaned} pictures cleaned."
    failed.each { puts "Couldn't be read: attachment #{_1}" }
  end
end

# Answers to forum emails, for the site's cron job, every two minutes:
#
#   */2 * * * *  cd /path/to/site && bin/rails radiant_forum:collect_replies
#
# It says nothing when there was nothing to do. One that starts before the
# last has finished leaves it to that one.
namespace :radiant_forum do
  desc "Post the replies in the forum's mailbox"
  task collect_replies: :environment do
    next unless RadiantForum::EmailReplies.wanted?

    # Rails' own queue for development lives in this process, and would be
    # lost with it.
    adapter = ActiveJob::Base.queue_adapter
    adapter.immediate = true if adapter.respond_to?(:immediate=)
    File.open(File.join(Dir.tmpdir, "radiant_forum-#{Digest::SHA256.hexdigest(RadiantForum::EmailReplies.address.to_s)[0, 16]}.lock"), "w") do |lock|
      next unless lock.flock(File::LOCK_EX | File::LOCK_NB)

      found = RadiantForum::ReplyMailbox.new.collect
      puts "Forum mailbox: #{found.map { |outcome, count| "#{count} #{outcome.tr("_", " ")}" }.join(", ")}" if found.any?
    end
  rescue RadiantForum::ReplyMailbox::Error => e
    abort e.message
  end

  desc "Check that the forum's mailbox can be reached, changing nothing"
  task check_mailbox: :environment do
    count = RadiantForum::ReplyMailbox.new.waiting
    puts "The mailbox #{RadiantForum::EmailReplies.address} can be read. Emails waiting: #{count}."
    puts "Replying by email is switched off in the forum's settings." unless RadiantForum::EmailReplies.wanted?
    puts "The site's address isn't set (site.host), so links in emails won't work." if RadiantForum::EmailReplies.website.empty?
  rescue RadiantForum::ReplyMailbox::Error => e
    abort e.message
  end
end

# Daily summaries, for the site's cron job, at a time of day that suits:
#
#   0 7 * * *  cd /path/to/site && bin/rails radiant_forum:daily_summaries
namespace :radiant_forum do
  desc "Email the forum's daily summaries to readers who chose them"
  task daily_summaries: :environment do
    next unless RadiantForum::DailySummaries.on?

    website = RadiantForum::EmailReplies.website
    abort "The site's address isn't set (site.host), so the emails would have no links. None were sent." if website.empty?
    adapter = ActiveJob::Base.queue_adapter
    adapter.immediate = true if adapter.respond_to?(:immediate=)
    count = RadiantForum::DailySummaries.queue(website)
    puts "Forum summaries: #{count}" if count.positive?
  end
end
