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
// - the buttons to follow and hide topics, and to thank someone, work in
//   place;
// - what's being written is kept in the browser until it's posted;
// - topics like a new one's title are shown under it;
// - files dropped on a form, or pasted into it, are attached, and listed;
// - a form's button works only once, and waits for pictures to upload.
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

// The cursor at the end of what's written: after a picture or table there,
// on a new line, as otherwise it would be selected, and then replaced.
function goToEnd(textarea) {
  const editor = editorFor(textarea)
  if (editor) {
    const root = editor.model.document.getRoot()
    editor.model.change((writer) => {
      const last = root.getChild(root.childCount - 1)
      if (last && editor.model.schema.isObject(last)) writer.appendElement("paragraph", root)
      writer.setSelection(root, "end")
    })
  }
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

// Thanks someone for a post, or takes it back.
async function thankInPlace(form, button) {
  const place = button.closest(".thanks")
  if (place.classList.contains("waiting")) return
  place.classList.add("waiting")
  const body = new FormData(form)
  body.append(button.name, button.value)
  try {
    const response = await fetch(button.formAction, { ...AS_FRAGMENT, method: "POST", body })
    if (!response.ok) throw new Error(`${button.formAction}: ${response.status}`)
    const box = document.createElement("div")
    box.innerHTML = await response.text()
    const answer = box.querySelector(".thanks")
    if (!answer) throw new Error(`${button.formAction}: no button came back`)
    place.replaceWith(answer)
    answer.querySelector("button")?.focus()
  } catch (error) {
    console.warn("The thanks couldn't be given in place", error)
    form.append(Object.assign(document.createElement("input"), { type: "hidden", name: button.name, value: button.value }))
    form.action = button.formAction
    form.submit()
  }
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

// Drafts. What's written in a form with a data-draft is kept in this browser,
// under that name, which starts with the reader's id. It's for a week from
// when they last wrote, and goes once it's posted or they sign out.
const DRAFT = "radiant-forum-draft:"
const DRAFT_KEPT_FOR = 7 * 24 * 60 * 60 * 1000
const saving = new Map()

// Storage can be full, or turned off: then there are no drafts.
function drafts(work) {
  try {
    return work(window.localStorage)
  } catch (error) {
    console.warn("Drafts can't be kept", error)
  }
}

const readDraft = (form) => drafts((storage) => JSON.parse(storage.getItem(DRAFT + form.dataset.draft)))

function forgetDrafts(unwanted) {
  drafts((storage) => Object.keys(storage).filter((key) => key.startsWith(DRAFT) && unwanted(key, storage)).forEach((key) => storage.removeItem(key)))
}

function tidyDrafts() {
  const cookie = (name) => document.cookie.split("; ").find((one) => one.startsWith(`${name}=`))?.split("=")[1]
  const forget = (name) => { document.cookie = `${name}=; path=/; max-age=0` }
  const posted = cookie("forum_posted")
  const signedOut = cookie("forum_signed_out")
  forgetDrafts((key, storage) => {
    if (signedOut || key === DRAFT + posted) return true
    try {
      return !(JSON.parse(storage.getItem(key)).at > Date.now() - DRAFT_KEPT_FOR)
    } catch {
      return true
    }
  })
  if (posted) forget("forum_posted")
  if (signedOut) forget("forum_signed_out")
}

const titleIn = (form) => form.querySelector("input[name='post[topic_attributes][name]']")
const forumIn = (form) => form.querySelector("select[name='post[topic_attributes][forum_id]']")

function saveDraft(form) {
  clearTimeout(saving.get(form))
  if (!saving.delete(form) || form.dataset.sent) return
  const textarea = form.querySelector("textarea")
  const editor = editorFor(textarea)
  const body = editor ? editor.getData() : textarea.value
  const title = titleIn(form)?.value || ""
  const key = DRAFT + form.dataset.draft
  drafts((storage) => {
    if (!body.trim() && !title.trim()) return storage.removeItem(key)
    storage.setItem(key, JSON.stringify({ at: Date.now(), body, title, forum: forumIn(form)?.value, html: !!editor }))
  })
}

function saveSoon(form) {
  clearTimeout(saving.get(form))
  saving.set(form, setTimeout(() => saveDraft(form), 800))
}

const saveAll = () => [...saving.keys()].forEach(saveDraft)

// Into a form nothing has been written in: one that came back with what's
// wrong has its words already.
function restoreDraft(form) {
  if (form.dataset.restored) return
  const textarea = form.querySelector("textarea")
  const editor = editorFor(textarea)
  if (!editor && form.querySelector("[data-member-editor]")) return // it's still starting
  form.dataset.restored = "true"
  const draft = readDraft(form)
  const title = titleIn(form)
  if (!draft || draft.html !== !!editor || (editor ? editor.getData() : textarea.value) || title?.value) return
  editor ? editor.setData(draft.body) : (textarea.value = draft.body)
  if (title) title.value = draft.title
  const forum = forumIn(form)
  if (forum && [...forum.options].some((option) => option.value === draft.forum)) forum.value = draft.forum
  form.querySelector(".draft_note").hidden = false
}

function discardDraft(form) {
  const textarea = form.querySelector("textarea")
  const editor = editorFor(textarea)
  editor ? editor.setData("") : (textarea.value = "")
  if (titleIn(form)) titleIn(form).value = ""
  clearTimeout(saving.get(form))
  saving.delete(form)
  drafts((storage) => storage.removeItem(DRAFT + form.dataset.draft))
  form.querySelector(".draft_note").hidden = true
  startWriting(form)
}

// Topics like the title being typed, the latest one asked for.
let asked = 0
let asking
function showSimilar(field) {
  const box = field.form.querySelector("[data-similar]")
  if (!box) return
  clearTimeout(asking)
  asking = setTimeout(async () => {
    const mine = ++asked
    const title = field.value.trim()
    let html = ""
    try {
      if (title.length > 3) html = await fetchFragment(`${box.dataset.similar}?${new URLSearchParams({ title })}`)
    } catch (error) {
      console.warn("Similar topics couldn't be found", error)
    }
    if (mine !== asked) return
    box.innerHTML = html
    box.hidden = !html.trim()
  }, 400)
}

// Pictures still on their way to the server. The form is sent when they're
// there, unless one of them failed.
function waitForPictures(form) {
  const editor = editorFor(form.querySelector("textarea"))
  if (!editor?.plugins.has("PendingActions") || !editor.plugins.has("FileRepository")) return false
  const pending = editor.plugins.get("PendingActions")
  if (!pending.hasAny) return false
  const pictures = [...editor.plugins.get("FileRepository").loaders]
  const button = form.querySelector("[type=submit]")
  button?.classList.add("waiting")
  if (!form.dataset.waiting) {
    form.dataset.waiting = "true"
    pending.once("change:hasAny", () => {
      delete form.dataset.waiting
      button?.classList.remove("waiting")
      if (!pictures.some((picture) => ["error", "aborted"].includes(picture.status))) form.requestSubmit(button)
    })
  }
  return true
}

// Files to attach. Dropped, pasted or chosen, they're added to those there
// already in the form's file field, which sends them. A picture dropped on
// the editor, or pasted into it, is the editor's, if it's a kind it takes.
const toAttach = new WeakMap()
// Not the one behind the editor's picture button.
const FILE_FIELD = ".upload_stack input[type=file]"
const fileField = (form) => form?.querySelector(FILE_FIELD)
const sameFile = (one, other) => ["name", "size", "lastModified"].every((what) => one[what] === other[what])

function setFiles(field, files) {
  toAttach.set(field, files)
  const held = new DataTransfer()
  files.forEach((file) => held.items.add(file))
  field.files = held.files
  const box = field.closest(".upload_stack").querySelector(".files_waiting")
  box.hidden = !files.length
  box.querySelector("ul").replaceChildren(...files.map((file, index) => {
    const item = document.createElement("li")
    const button = document.createElement("button")
    Object.assign(button, { type: "button", textContent: box.dataset.remove })
    button.setAttribute("aria-label", `${box.dataset.remove}: ${file.name}`)
    button.dataset.unattach = index
    item.append(file.name, " ", button)
    return item
  }))
}

function addFiles(field, files) {
  const have = toAttach.get(field) || []
  setFiles(field, [...have, ...[...files].filter((file) => !have.some((other) => sameFile(file, other)))])
}

function unattach(button) {
  const field = fileField(button.closest("form"))
  setFiles(field, toAttach.get(field).filter((_, index) => index !== Number(button.dataset.unattach)))
  field.focus()
}

// Folders can't be attached, though they come as files.
function filesIn(transfer) {
  const folders = [...transfer.items].filter((item) => item.kind === "file").map((item) => !!item.webkitGetAsEntry?.()?.isDirectory)
  return [...transfer.files].filter((_, index) => !folders[index])
}

// Of some files, those that aren't for the editor.
function notForEditor(target, files) {
  const editable = target.closest(".ck-editor__editable")
  if (!editable) return files
  const types = target.closest("form").querySelector("[data-member-editor]")?.dataset.uploadTypes?.split(" ") || []
  return files.filter((file) => !types.includes(file.type.replace("image/", "")))
}

const formDraggedOver = (event) => {
  const form = event.target.closest?.("form")
  return event.dataTransfer?.types.includes("Files") && fileField(form) ? form : null
}
const noDropping = () => document.querySelectorAll("form.dropping").forEach((form) => form.classList.remove("dropping"))

// Before the editor, which would ignore a file that isn't a picture.
document.addEventListener("dragover", (event) => {
  const form = formDraggedOver(event)
  if (!form) return noDropping()
  event.preventDefault()
  form.classList.add("dropping")
}, true)
document.addEventListener("dragleave", (event) => { if (!event.relatedTarget) noDropping() })
document.addEventListener("drop", (event) => {
  noDropping()
  const form = formDraggedOver(event)
  if (!form) return
  event.preventDefault()
  addFiles(fileField(form), notForEditor(event.target, filesIn(event.dataTransfer)))
}, true)
// What's copied from Word or a spreadsheet can come with files of its own,
// which aren't meant.
document.addEventListener("paste", (event) => {
  const form = event.target.closest?.("form")
  if (!fileField(form) || !event.clipboardData.files.length || event.clipboardData.types.includes("text/html")) return
  const all = filesIn(event.clipboardData)
  const files = notForEditor(event.target, all)
  if (!files.length) return
  addFiles(fileField(form), files)
  if (files.length < all.length) return
  // Or its name would be pasted too.
  event.preventDefault()
  event.stopPropagation()
}, true)
document.addEventListener("change", (event) => {
  if (event.target.matches(FILE_FIELD)) addFiles(event.target, event.target.files)
})

// Buttons that need the script are hidden until it's here.
function prepare(box) {
  box.querySelectorAll("form[data-draft]").forEach(restoreDraft)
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
  } else if (event.target.closest("button[data-unattach]")) {
    unattach(event.target.closest("button[data-unattach]"))
  } else if (event.target.closest("button[data-discard-draft]")) {
    discardDraft(event.target.closest("form"))
  } else if (event.target.closest("a[href$='/logout']")) {
    saving.clear()
    forgetDrafts(() => true)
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
  } else if (event.submitter?.closest(".thanks")) {
    event.preventDefault()
    thankInPlace(form, event.submitter)
  } else if (form.matches(".forum_post_form, .post_removal form, .post_report form")) {
    if (form.dataset.sent) return event.preventDefault()
    if (form.querySelector("textarea") && waitForPictures(form)) return event.preventDefault()
    if (form.dataset.draft) saveDraft(form)
    form.dataset.sent = "true"
    form.querySelector("[type=submit]")?.classList.add("waiting")
  }
})

document.addEventListener("input", (event) => {
  const form = event.target.closest(".forum_post_form")
  if (!form) return
  if (form.dataset.draft && form.dataset.restored) saveSoon(form)
  if (event.target === titleIn(form)) showSimilar(event.target)
})
document.addEventListener("member-editor:ready", (event) => {
  const form = event.target.closest("form[data-draft]")
  if (form) restoreDraft(form)
})
document.addEventListener("member-editor:change", (event) => {
  const form = event.target.closest("form[data-draft]")
  if (form?.dataset.restored) saveSoon(form)
})
window.addEventListener("pagehide", saveAll)
document.addEventListener("visibilitychange", () => { if (document.hidden) saveAll() })

// Back to a page that was left by sending its form: it can be sent again.
window.addEventListener("pageshow", () => {
  document.querySelectorAll("form[data-sent]").forEach((form) => {
    delete form.dataset.sent
    form.querySelector("[type=submit]")?.classList.remove("waiting")
  })
})

tidyDrafts()
prepare(document)
