module RadiantForum
  # What this adds to the page editor's "Add from the site" menu, if the CKEditor
  # extension is installed. The words are in the locale file, under site_forms.
  module EditorForms
    def self.add(editor = defined?(::RadiantCkEditorFilter) && ::RadiantCkEditorFilter)
      return unless editor.respond_to?(:form)

      editor.form "latest_topics", needs: "forum:topics:latest", block: true,
        fields: { number: { type: :number, start: 5 } },
        code: '<r:forum:topics:latest limit="%{number}" />'
    end
  end
end
