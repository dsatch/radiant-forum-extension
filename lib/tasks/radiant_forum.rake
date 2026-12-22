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
