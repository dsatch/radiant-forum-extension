// The forum's script, linked by r:forum_js. The old one needed jQuery; this
// does the same without it, when the page loads:
//
// - links with the class "remote", in a post or where one's to be added,
//   open their form in place;
// - attached files can be put into the text;
// - attached pictures open over the page;
// - the search form shows its results in #results, if the layout has one;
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
    holder.append(box)
    box.addEventListener("click", (event) => {
      if (!event.target.closest(".cancel")) return
      event.preventDefault()
      closeForm(holder)
      link.focus()
    })
    prepare(box)
    await startEditors(box)
    box.querySelector("input:not([type=hidden]), textarea")?.focus()
  } catch (error) {
    console.warn("The form couldn't be opened in place", error)
    window.location.assign(link.href)
  } finally {
    link.classList.remove("waiting")
  }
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
  const textarea = document.getElementById(button.dataset.insertInto)
  const html = button.dataset.html
  const event = new CustomEvent("member-editor:insert", { cancelable: true, detail: { html } })
  // The editor takes it. Without one, it goes in the text box.
  if (textarea && textarea.dispatchEvent(event)) {
    textarea.setRangeText(html, textarea.selectionStart, textarea.selectionEnd, "end")
    textarea.focus()
  }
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

// Buttons that need the script are hidden until it's here.
function prepare(box) {
  box.querySelectorAll("button[data-insert-into]").forEach((button) => { button.hidden = false })
}

document.addEventListener("click", (event) => {
  if (event.button || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return
  const link = event.target.closest("a.remote")
  const holder = link?.closest(".post:not(a), .new_post")
  const picture = event.target.closest(".post_attachments a.thumbnail")
  const insert = event.target.closest("button[data-insert-into]")
  if (holder) {
    event.preventDefault()
    openForm(link, holder)
  } else if (picture) {
    event.preventDefault()
    openPicture(picture)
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
