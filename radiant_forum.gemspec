require_relative "lib/radiant_forum/version"

Gem::Specification.new do |spec|
  spec.name        = "radiant_forum"
  spec.version     = RadiantForum::VERSION
  spec.authors     = [ "William Ross", "Benny Degezelle", "Craig Ambrose", "Robert Guthrie", "Dean Satchell" ]
  spec.homepage    = "https://github.com/dsatch/radiant-forum-extension"
  spec.summary     = "Discussion forums and page comments for Radiant CMS."
  spec.description = "Forums, topics and replies for a site's readers, with attached files, and comments on Radiant pages."
  spec.license     = "MIT"

  spec.required_ruby_version = ">= 3.3"

  spec.metadata["homepage_uri"]    = spec.homepage
  spec.metadata["source_code_uri"] = spec.homepage

  spec.files = Dir.chdir(File.expand_path(__dir__)) do
    Dir["{app,config,db}/**/*", "lib/radiant_forum.rb", "lib/radiant_forum/**/*", "lib/tasks/**/*", "LICENSE", "README.md"]
  end

  # Readers and groups come from the reader extension.
  spec.add_dependency "radiant_reader", ">= 4.0.0.alpha"
  # Posts are written in Textile, and cleaned before they're shown.
  spec.add_dependency "RedCloth", "~> 4.3"
  spec.add_dependency "sanitize", ">= 6.0"
  # Reads the mailbox for answers to forum emails.
  spec.add_dependency "net-imap", ">= 0.5"
  # Makes the thumbnails, with libvips, which must be installed on the
  # server (brew install vips, apt install libvips42).
  spec.add_dependency "image_processing", "~> 1.14"
  spec.add_dependency "ruby-vips", "~> 2.1"
end
