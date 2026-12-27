// The forum's script, linked by r:forum_js. The old one needed jQuery; this
// does the same without it, when the page loads:
//
// - links with the class "remote", in a post or where one's to be added,
//   open their form in place;
// - a comment's form opens under the reply it's on, after its comments;
// - "Quote" puts a post, or what's selected in it, into the reply form;
// - attached files can be put into the text;
// - attached pictures open over the page;
// - the search form shows its results in #results, if the layout has one;
// - the buttons to follow and hide topics work in place;
// - a form's button works only once.
//
// Forms are sent as any form is, so the page comes back with the new post,
// or with what's wrong. Not kept from the old one: hiding a topic's first
// post on its later pages, since topics are all on one page now.

const AS_FRAGMENT = { headers: { Accept: "text/javascript", "X-Requested-With": "XMLHttpRequest" }, credentials: "same-origin" }

async function fetchFragment(url) {
  const response = await fetch(url, AS_FRAGMENT)
  if (!response.ok) throw new Error(`${url}: ${response.status}`)
  return response.text()
}

// Opens a link's form in place of the post's text, once it's been fetched.
// If it can't be, the link is followed.
async function openForm(link, holder) {
  link.classList.add("waiting")
  try {
    const html = await fetchFragment(link.href)
    closeForm(holder)
    const box = document.createElement("div")
    box.className = "remote_form"
    box.innerHTML = html
    const wrapper = holder.querySelector(":scope > .wrapper")
    if (wrapper) wrapper.hidden = true
    // In the post's place, ahead of any comments on it.
    wrapper ? wrapper.after(box) : holder.append(box)
    box.addEventListener("click", (event) => {
      if (!event.target.closest(".cancel")) return
      event.preventDefault()
      closeForm(holder)
      link.focus()
    })
    prepare(box)
    await startEditors(box)
    startWriting(box)
  } catch (error) {
    console.warn("The form couldn't be opened in place", error)
    window.location.assign(link.href)
  } finally {
    link.classList.remove("waiting")
  }
}

// CKEditor, when it's in a text box's place.
const editorFor = (textarea) => textarea.parentElement.querySelector(".ck-editor__editable")?.ckeditorInstance

// The cursor at the end of what's written.
function goToEnd(textarea) {
  const editor = editorFor(textarea)
  if (editor) editor.model.change((writer) => writer.setSelection(editor.model.document.getRoot(), "end"))
  else textarea.setSelectionRange(textarea.value.length, textarea.value.length)
}

// The cursor in the form's first field, or in the editor in its place.
function startWriting(box) {
  const field = box.querySelector("input:not([type=hidden]), textarea")
  const editor = field?.matches("textarea") && editorFor(field)
  editor ? editor.editing.view.focus() : field?.focus()
  box.scrollIntoView({ block: "nearest" })
}

function closeForm(holder) {
  holder.querySelector(":scope > .remote_form")?.remove()
  const wrapper = holder.querySelector(":scope > .wrapper")
  if (wrapper) wrapper.hidden = false
}

// Scripts that come in a fragment don't run by themselves.
async function startEditors(box) {
  const controls = box.querySelectorAll("[data-member-editor]")
  const src = box.querySelector("script[type=module][src*=member_editor]")?.src
  if (!controls.length || !src) return
  const { startMemberEditor } = await import(src)
  for (const control of controls) await startMemberEditor(control)
}

function insertAttachment(button) {
  insertHtml(document.getElementById(button.dataset.insertInto), button.dataset.html)
}

function insertHtml(textarea, html) {
  const event = new CustomEvent("member-editor:insert", { cancelable: true, detail: { html } })
  // The editor takes it. Without one, it goes in the text box.
  if (textarea && textarea.dispatchEvent(event)) {
    textarea.setRangeText(html, textarea.selectionStart, textarea.selectionEnd, "end")
    textarea.focus()
  }
}

// What a reader has selected in the post, or else all of it but for what it
// quotes itself.
function quotedHtml(post) {
  const text = post.querySelector(":scope > .wrapper .post_text")
  const chosen = window.getSelection()
  const box = document.createElement("div")
  if (chosen.rangeCount && !chosen.isCollapsed && text.contains(chosen.getRangeAt(0).commonAncestorContainer)) {
    box.append(chosen.getRangeAt(0).cloneContents())
  } else {
    box.append(...text.cloneNode(true).childNodes)
    box.querySelectorAll("blockquote").forEach((quote) => quote.remove())
  }
  if (!box.querySelector("p, ul, ol, table, figure, h1, h2, h3, h4, h5, h6, pre, div")) box.innerHTML = `<p>${box.innerHTML}</p>`
  return box.innerHTML.trim()
}

function quote(button) {
  const form = document.querySelector(".replyform:not(.comments .replyform) .forum_post_form")
  const textarea = form?.querySelector("textarea")
  if (!textarea) return
  const who = document.createElement("strong")
  who.textContent = button.dataset.quote
  // After anything written already, ready to write below it.
  goToEnd(textarea)
  insertHtml(textarea, `<blockquote><p>${who.outerHTML}</p>${quotedHtml(button.closest(".post"))}</blockquote><p>&nbsp;</p>`)
  goToEnd(textarea)
  form.scrollIntoView({ block: "center" })
}

function openPicture(link) {
  const links = [...document.querySelectorAll(".post_attachments a.thumbnail")]
  const viewer = document.createElement("dialog")
  viewer.className = "forum_gallery"
  const picture = document.createElement("img")
  const show = (index) => {
    link = links[(index + links.length) % links.length]
    picture.src = link.href
    picture.alt = link.querySelector("img")?.alt || ""
  }
  viewer.append(picture)
  viewer.addEventListener("click", () => viewer.close())
  viewer.addEventListener("close", () => { viewer.remove(); link.focus() })
  viewer.addEventListener("keydown", (event) => {
    if (event.key === "ArrowRight") show(links.indexOf(link) + 1)
    if (event.key === "ArrowLeft") show(links.indexOf(link) - 1)
  })
  document.body.append(viewer)
  show(links.indexOf(link))
  viewer.showModal()
}

async function searchInPlace(form, results) {
  results.classList.add("waiting")
  try {
    results.innerHTML = await fetchFragment(`${form.action}?${new URLSearchParams(new FormData(form))}`)
  } catch {
    form.submit()
  } finally {
    results.classList.remove("waiting")
  }
}

// Follow, Hide and so on: the form comes back with its new buttons.
async function chooseInPlace(form, button) {
  const values = new FormData(form)
  values.set(button.name, button.value)
  form.classList.add("waiting")
  try {
    const response = await fetch(form.action, { ...AS_FRAGMENT, method: "POST", body: values })
    if (!response.ok) throw new Error(`${form.action}: ${response.status}`)
    const box = document.createElement("div")
    box.innerHTML = await response.text()
    const answer = box.querySelector("form.topic_choice")
    if (!answer) throw new Error(`${form.action}: no buttons came back`)
    form.replaceWith(answer)
    answer.querySelector("button").focus()
  } catch (error) {
    console.warn("The choice couldn't be made in place", error)
    const chosen = Object.assign(document.createElement("input"), { type: "hidden", name: button.name, value: button.value })
    form.append(chosen)
    form.submit()
  }
}

// Buttons that need the script are hidden until it's here.
function prepare(box) {
  box.querySelectorAll("button[data-insert-into]").forEach((button) => { button.hidden = false })
  if (document.querySelector(".replyform")) box.querySelectorAll("button[data-quote]").forEach((button) => { button.hidden = false })
}

document.addEventListener("click", (event) => {
  if (event.button || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return
  const link = event.target.closest("a.remote")
  const holder = link && (document.getElementById(link.dataset.into) || link.closest(".post:not(a), .new_post"))
  const picture = event.target.closest(".post_attachments a.thumbnail")
  const insert = event.target.closest("button[data-insert-into]")
  if (holder) {
    event.preventDefault()
    openForm(link, holder)
  } else if (picture) {
    event.preventDefault()
    openPicture(picture)
  } else if (event.target.closest("button[data-quote]")) {
    quote(event.target.closest("button[data-quote]"))
  } else if (insert) {
    insertAttachment(insert)
  }
})

document.addEventListener("submit", (event) => {
  const form = event.target
  const results = document.getElementById("results")
  if (form.matches(".forum_search")) {
    if (!results) return
    event.preventDefault()
    searchInPlace(form, results)
  } else if (form.matches(".topic_choice") && event.submitter?.name) {
    event.preventDefault()
    if (!form.matches(".waiting")) chooseInPlace(form, event.submitter)
  } else if (form.matches(".forum_post_form, .post_removal form")) {
    if (form.dataset.sent) return event.preventDefault()
    form.dataset.sent = "true"
    form.querySelector("[type=submit]")?.classList.add("waiting")
  }
})

// Back to a page that was left by sending its form: it can be sent again.
window.addEventListener("pageshow", () => {
  document.querySelectorAll("form[data-sent]").forEach((form) => {
    delete form.dataset.sent
    form.querySelector("[type=submit]")?.classList.remove("waiting")
  })
})

prepare(document)
