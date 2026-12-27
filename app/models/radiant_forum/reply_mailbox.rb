require "net/imap"

module RadiantForum
  # The mailbox for answers to forum emails, read by IMAP. Each email is
  # taken once, then moved to one of two folders: Posted, or Not posted.
  # Nothing is deleted.
  class ReplyMailbox
    class Error < StandardError; end

    POSTED = "Posted".freeze
    NOT_POSTED = "Not posted".freeze
    AT_ONCE = 100
    BIGGEST = 25 * 1024 * 1024
    # The database is away or busy: the email stays, for next time.
    LATER = [ActiveRecord::ConnectionNotEstablished, ActiveRecord::ConnectionFailed, ActiveRecord::QueryAborted,
             ActiveRecord::TransactionRollbackError].freeze

    # Tests give their own.
    class_attribute :connection, default: ->(server) { Net::IMAP.new(server, port: 993, ssl: true, open_timeout: 15, idle_response_timeout: 15) }

    # How many of each outcome.
    def collect
      open do |imap|
        posted, not_posted = [POSTED, NOT_POSTED].map { folder(imap, _1) }
        imap.select("INBOX")
        imap.uid_search(["ALL"]).to_a.first(AT_ONCE).map do |uid|
          outcome = take(imap, uid)
          move(imap, uid, %w[posted repeat].include?(outcome) ? posted : not_posted)
          outcome
        end.tally
      end
    end

    # How many emails are waiting, to show that it can be reached.
    def waiting
      open do |imap|
        imap.examine("INBOX")
        imap.uid_search(["ALL"]).to_a.size
      end
    end

    private

    def open
      raise Error, "The site's credentials need forum_mailbox's server, username and password." unless EmailReplies.set_up?

      details = EmailReplies.credentials
      imap = connection.call(details[:server])
      imap.login(details[:username], details[:password])
      yield imap
    rescue Net::IMAP::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, IOError, Timeout::Error => e
      raise Error, "The forum's mailbox couldn't be read: #{e.message}"
    ensure
      close(imap)
    end

    def close(imap)
      imap&.logout
      imap&.disconnect
    rescue StandardError
      nil
    end

    # The folder's full name, made if it isn't there. Some servers only
    # allow folders inside the inbox.
    def folder(imap, name)
      inside = "INBOX#{imap.list("", "")&.first&.delim || "."}#{name}"
      found = [name, inside].find { imap.list("", _1).present? }
      return found if found

      begin
        imap.create(name)
        name
      rescue Net::IMAP::NoResponseError
        imap.create(inside)
        inside
      end
    end

    # One email that can't be read mustn't stop the rest.
    def take(imap, uid)
      return "too_big" if imap.uid_fetch(uid, "RFC822.SIZE").first.attr["RFC822.SIZE"].to_i > BIGGEST

      raw = imap.uid_fetch(uid, "BODY.PEEK[]").first.attr["BODY[]"]
      IncomingReply.take(raw)
    rescue *LATER, Net::IMAP::Error, SystemCallError, IOError
      raise
    rescue StandardError => e
      Rails.logger.error "An email to the forum couldn't be posted: #{e.class}: #{e.message}"
      "failed"
    end

    def move(imap, uid, folder)
      return imap.uid_move(uid, folder) if imap.capable?("MOVE")

      imap.uid_copy(uid, folder)
      imap.uid_store(uid, "+FLAGS.SILENT", [:Deleted])
      imap.capable?("UIDPLUS") ? imap.uid_expunge(uid) : imap.expunge
    end
  end
end
