module RadiantForum
  # What this adds to the page editor's "Add from the site" menu, if the CKEditor
  # extension is installed. The words are in the locale file, under site_forms.
  module EditorForms
    def self.add(editor = defined?(::RadiantCkEditorFilter) && ::RadiantCkEditorFilter)
      return unless editor.respond_to?(:form)

      editor.form "latest_topics", needs: "forum:topics:latest", block: true,
        fields: { number: { type: :number, start: 5 } },
        code: '<r:forum:topics:latest limit="%{number}" />'
      tags(editor) if editor.respond_to?(:tag)
    end

    # What its tags do, for the outline of tags inside tags. The words are under
    # site_tags.
    def self.tags(editor)
      editor.tag "forum:topics:each", job: :each, to: :topic, fields: { limit: { type: :number, start: 5 } }
      editor.tag "group:latest_topics:each", job: :each, in: :group, to: :topic, write: "latest_topics:each", fields: { count: { type: :number, start: 5 } }
      %w[link name author date].each { editor.tag "forum:topic:#{_1}", job: :show, in: :topic }
      editor.tag "group:if_topics", job: :if, in: :group, write: "if_topics", opposite: true
    end
  end
end
