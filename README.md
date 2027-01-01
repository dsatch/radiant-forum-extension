# Forum for Radiant

Discussion forums and page comments for a Radiant CMS site's readers. **How to use and run the forum is in the [forum manual](docs/manual.md);** this README is for developers.

This is the `rails8` branch, for Radiant on Rails 8. The gem is `radiant_forum`. The old extension is in `legacy/`, unchanged, at 9f5438f: the version the NZFFA site runs (5518600), with its later fixes for deleted readers.

## What it does

- **Forums** (shown as categories) hold topics, and topics hold posts. A reply can have comments, one level deep (`posts.parent_id`). Readers start topics, reply, comment and quote, and can change a post for a while after writing it (`forum.editable_period`), or until someone replies (`forum.editable_until_reply?`), or delete it, unless someone has answered it. A reply removed from above its comments leaves its place, blanked (`posts.removed_at`). Administrators can change and delete anyone's posts, and make a topic sticky or locked.
- **Moderators** (`forum_moderators`) are readers named on a forum's admin page, while they can see it. On the site, in their forums, they delete posts, lock, stick, move and join topics, choose the best answer and settle reports. They can't change anyone's words. Each thing done is in `forum_moderations`, listed under Forum → Moderation.
- **What a moderator deletes is set aside** (`posts.restorable`, `topics.removed_at`), and an administrator can put it back for 30 days (`RadiantForum::Removal`). `radiant_forum:tidy` then deletes it. The admin's own Remove, and writers' deletes, are for good.
- **Joined topics**: the old topic's address leads to the other (`forum_joined_topics`), for emailed replies too.
- **Reports** (`forum_reports`) are emailed to a forum's moderators, or to `forum.reports_to`. **Thanks** (`forum_thanks`) can be turned off with `forum.thanks?`. **Best answers** are `topics.best_answer_id`, chosen by whoever started the topic or a moderator.
- **Groups**: give a forum reader groups, and only they can see it, its topics, posts and attached files, or post there. A signed-out visitor is asked to sign in; a reader in none of its groups is told which groups can see it.
- **Files** can be attached to a post, by choosing, dropping or pasting them, then put into its text. The server makes thumbnails of pictures.
- **Pictures** can be pasted or dragged into the editor. Each is uploaded at once (`post_attachments.pasted`), seen only by its reader until the post is saved, and deleted when it's taken out of the text. Have cron delete those never posted, after two weeks, and what moderators deleted, after 30 days: `30 3 * * * cd /path/to/site && bin/rails radiant_forum:tidy`
- **Photos** are made ready when they're added (`RadiantForum::Photo`): no larger than `forum.attachment.picture_size`, turned upright, and without where they were taken unless `forum.attachment.keep_location?` is on. HEIC becomes JPEG, if the server's libvips can read it: `bin/rails runner 'p RadiantForum::Photo.reads_heic?'`. If it can't, HEIC photos are refused, or kept as files when locations are kept. `radiant_forum:clean_photos` takes the location out of pictures already there, which can't be undone.
- **Drafts** of new posts are kept by the browser (localStorage) for a week, until they're posted or the reader signs out.
- **Similar topics** are listed as a new topic's title is typed, by the words in topics' titles and posts.
- **Emails**: tick "Email new posts to these groups" on a forum and everyone active in its groups is emailed each new topic and reply, except the person who wrote it. Whoever follows a topic is emailed about it too, whatever the forum's tick, while they can see it. Readers choose an email for each post, one daily summary or none (`readers.forum_email_choice`), on the account page or from the link in each email. Nothing is sent for page comments, or to the membership manager's placeholder addresses.
- **Following and hiding**: a reader can follow a topic, which posting in it also does, or hide it from their lists and emails. That, and when they last read it, is in `forum_topic_readers`. Posts since then are marked as new, but none from before the reader joined, or before the site had this (`readers.forum_read_at`).
- **Daily summaries**: turn on `forum.daily_summaries?` and set `site.host`, and have cron send them: `0 7 * * * cd /path/to/site && bin/rails radiant_forum:daily_summaries`. Readers aren't offered them until the setting is on.
- **Page comments**: put `<r:comments:all />` in a layout. Each page's edit form has ticks for whether comments are shown, and whether they're closed.
- **Answering by email**: with `forum.email_replies?` on, and a forum's own tick for it, people can reply to that forum's emails, and what they write above the marked line is posted as theirs: as a comment, if the email was about a reply or a comment. Each email has a signed code for its reader and topic, in its Message-ID and its last line, and a reply must also come from the address on the reader's account. Anything refused is answered with the reason, except automatic emails and strangers', which are ignored. Attachments aren't posted. To set it up:
  1. Make a mailbox only for this, such as `forum@example.org`.
  2. Put it in the site's encrypted credentials (`bin/rails credentials:edit`). It's read by IMAP, on port 993. Add `address` if the username isn't the email address.

         forum_mailbox:
           server: mail.example.org
           username: forum@example.org
           password: ...

  3. Check it: `bin/rails radiant_forum:check_mailbox`
  4. Have cron collect the replies: `*/2 * * * * cd /path/to/site && bin/rails radiant_forum:collect_replies`
  5. Set `site.host`, for the links in emails, turn on the setting, and tick it on each forum that wants it.

  Emails taken are moved to the mailbox's folders Posted and Not posted, and never deleted. What became of each is in `forum_email_replies`, without its words.
- **Radius tags** for topics, posts, comments and a group's forums are listed under Available Tags on the page form.
- **The Forum tab** in the admin lists the topics, categories and posts, for administrators only.
- **Search** and **RSS feeds**.

## Installing

It needs the [reader extension](https://github.com/dsatch/radiant-reader-extension).

    gem "radiant_forum", github: "dsatch/radiant-forum-extension", branch: "rails8"

Then copy and run its migration. The server needs [libvips](https://www.libvips.org) for thumbnails. Files are kept by Active Storage, wherever the site's `config/storage.yml` says.

The pages go in the Radiant layout named by `forum.layout`, or else `reader.layout`. The layout needs `<r:content />`, with `<r:forum_css />` and `<r:forum_js />` in its head, and `<r:content part="signals" />` for messages such as "The topics are joined". It can also show these parts, such as `<r:content part="sidebar" />`: `header`, `section_navigation`, `introduction`, `context`, `sidebar`, `search`, `latest`, `busiest`, `forums`, `newtopic`, `pagination`, `messages`, `first_post`, `reply_form`, `signals`, `controls`, `footer`, `feedlink` and `feedurl`.

### Colours and styles

The forum's stylesheet uses the site's own fonts. Its colours are seven custom properties, which a site can set on `:root` in its own stylesheet, wherever that's linked:

    :root {
      --forum-accent: #17508a;       /* links and buttons */
      --forum-accent-dark: #0f3559;  /* the same, when pointed at */
      --forum-tint: #f1f5fa;         /* behind quotes and initials */
      --forum-line: #d8e1ec;         /* between posts */
      --forum-muted: #566270;        /* dates and notes */
      --forum-new: #8a3600;          /* "3 new" */
      --forum-new-tint: #fdf0e4;     /* and behind it */
    }

### Emails

They come from `email.name` and `email.address`, on the Readers settings page, and nothing is sent until there's an address. Links use the `site.host` setting, or else the address the post was written at.

They're sent by Active Job, so a writer isn't kept waiting. Rails' own default queue works, but forgets what it hasn't sent when the site restarts. For a live site, use one that remembers, such as Solid Queue.

### The editor

With the [CKEditor extension](https://github.com/dsatch/radiant-ck_editor_filter-extension) installed, posts are written in an editor with headings, lists, quotes, alignment, links, pictures and tables. Without it, or with `forum.toolbar?` off, they're written in a text box, in Textile with smilies, as before, now shown as emoji.

The page editor's **Add from the site** menu has **Latest forum topics**, to list them on any page.

What's shown is always cleaned: scripts, most styles and all Radius tags are removed.

## Settings

On the Readers settings page, except the last six.

| Setting | Default | |
| --- | --- | --- |
| `forum.name` | | what the site calls its forum, in headings and links; blank for "Forum" |
| `forum.public?` | true | off: only signed-in readers see any of it |
| `forum.cached?` | true | lets browsers and proxies keep the pages, but only those the same for everyone |
| `forum.layout` | | |
| `forum.toolbar?` | true | use the editor |
| `forum.editable_period` | 30 | minutes; blank for no limit |
| `forum.editable_until_reply?` | false | people can change a post until someone else answers it, whatever the editable period |
| `forum.allow_page_comments?` | true | |
| `forum.commentable_period` | 7 | days after a page is published; 0 for no limit |
| `forum.allow_attachments?` | true | |
| `forum.email_words` | 60 | how many words of a post are emailed |
| `forum.email_whole_post?` | false | email all of it, whatever `forum.email_words` says |
| `forum.email_replies?` | false | forum emails can be answered by email; needs a mailbox, and a tick on the forum (see Emails, above) |
| `forum.daily_summaries?` | false | offers one email a day; needs cron (see above) |
| `forum.offer_rss?` | false | shows links to the feeds |
| `forum.attachment.content_types` | | the types allowed, with commas; blank for any |
| `forum.attachment.max_size` | 10 | MB |
| `forum.attachment.picture_size` | 2000 | pixels, a picture's longest side; blank or 0 for no limit |
| `forum.attachment.keep_location?` | false | keeps where photos were taken in them |
| `forum.thanks?` | true | people can thank each other for posts |
| `forum.reports_to` | | who's emailed about reports in a forum with no moderators |
| `forum.cache_duration` | 60 | minutes |
| `forum.default_forum` | | where a topic goes if its form doesn't say |
| `forum.paginate_posts?`, `forum.posts_per_page` | true, 20 | |
| `forum.allow_search_by_reader?` | true | |
| `forum.path` | forum | the pages' address; needs a restart |
| `forum.help_url`, `forum.image_zoom_size` | | a help link; the size a thumbnail opens |

With `reader.login_to` set to `forum`, signing in leads to the forum. More picture sizes can be named in `assets.additional_thumbnails`, such as `normal=640x640>`.

## Moving an old site

The tables keep their names, so everything carries over. The migrations add only what's missing. Discussions already there stay as they were, with every answer a reply, and keep the rule that a post is answered when anyone else posts after it. Then bring in the attached files:

    bundle exec rake "radiant_forum:import_files[/path/to/old/post_attachments]"

It copies the files, leaves the old ones alone, lists any that are missing, and can be run again. Addresses are the same as before, for pages and files.

Old posts are shown as they were. One opened in the editor and saved becomes HTML.

## Changes from the old extension

Mistakes put right:

- **Anyone signed in could change or delete any post** by its address. The check was there, but didn't stop them.
- **Anyone could open any attached file**, even from a forum with groups.
- **A reader could post to a locked or private topic**, or as someone else, by changing what the form sent.
- **Private forums' pages could be kept by shared caches.**
- **Names in Radius tags weren't escaped**, so a topic's name could carry a script.
- `r:forum:post:context` had "new topic" and "new reply" the wrong way round.
- These failed: changing or deleting page comments, `r:comment`, `r:comments:each paginated="true"`, the `r:group` topic tags, `r:group:new_topic_link`, and deleting a topic that has no category.

Different:

- A topic must have a category, when there are any. Administrators can choose any of them.
- Web pages and SVG files are downloaded, not shown. A file's type comes from the file, not from the browser.
- `r:forum:topics:latest`, `r:forum:topics:each` and `r:forum:posts:each` list what a signed-out visitor can see.
- The search form offers people with posts the visitor can see.
- A topic's replies are oldest first, with the form for adding one at the end. They were newest first.
- `r:forum:posts:each` and the other tags leave out removed replies.
- The script needs no jQuery. Forms open in place, but saving loads the page.

Not kept: the old moderators, which had no table; the old email about new posts, which was never sent; the panel for the dashboard extension; and the parts for several sites in one Radiant.

## Tests

    bundle exec rake

## Acknowledgements

William Ross of spanner ltd wrote the original, based on Beast, the Ruby on Rails forum by Rick Olson and Josh Goebel, whose licence says its "Ruby and JavaScript source are MIT/BSD licensed". Benny Degezelle, Craig Ambrose and Robert Guthrie worked on it after that. Rails 8 version by Dean Satchell.

## Licence

MIT. See [LICENSE](LICENSE).
