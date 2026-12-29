import { Controller } from "@hotwired/stimulus"

// 새 초안 단일 화면 통합 플로우(9.7) — submit을 가로채
// ① create(JSON)로 초안 생성 → ② 선택한 사진을 한 장씩 순차 업로드 → ③ 캡션 생성 요청 → edit 화면 이동.
// 진행 단계를 화면에 표시하고, 실패 시 한글 안내 후 버튼을 되살린다(이중 제출 방지 — 제출 시작 시 disabled).
// Turbo Drive는 꺼져 있어 CSRF 토큰을 직접 실어 보낸다. 사진 업로드 방식은 edit의 post-draft-upload와 동일 패턴.
export default class extends Controller {
  static targets = ["input", "fileNote", "counter", "statusList", "thumbnails",
                    "description", "descriptionError", "progress", "button"]

  connect() {
    this.csrfToken = document.querySelector('meta[name="csrf-token"]')?.content
    this.files = []
  }

  // file input change — File 목록만 확보(업로드는 초안 생성 뒤 시작). 초과분은 차단 안내.
  select(event) {
    const picked = Array.from(event.target.files || [])
    this.files = picked.slice(0, this.maxValue())
    this.statusListTarget.innerHTML = ""
    this.thumbnailsTarget.innerHTML = ""
    this.files.forEach((file) => this.addRow(file.name))

    if (picked.length === 0) return
    if (picked.length > this.maxValue()) {
      this.showFileNote(`사진은 최대 ${this.maxValue()}장까지 — 초과한 ${picked.length - this.maxValue()}장은 제외했습니다.`)
    } else {
      this.hideFileNote()
    }
  }

  async submit(event) {
    event.preventDefault() // HTML 제출 대신 JSON create → 순차 업로드 → 캡션 생성 요청
    this.hideError()

    const description = this.descriptionTarget.value.trim()
    if (description === "") {
      this.showError("사진 설명을 입력해 주세요.")
      this.descriptionTarget.focus()
      return
    }

    this.buttonTarget.disabled = true
    try {
      const draft = await this.createDraft(description, this.memoValue())
      this.progressTarget.textContent = "초안을 만들었습니다. 사진 업로드 중…"
      this.progressTarget.classList.remove("hidden")

      await this.uploadImages(draft.add_image_url)

      this.progressTarget.textContent = "캡션 생성을 요청합니다 — 편집 화면으로 이동합니다"
      await fetch(draft.generate_caption_url, {
        method: "POST",
        headers: { "X-CSRF-Token": this.csrfToken, Accept: "text/vnd.rails+html" },
      })

      this.progressTarget.textContent = "캡션 생성 중 — 편집 화면으로 이동합니다"
      location.href = draft.edit_url
    } catch (error) {
      this.progressTarget.classList.add("hidden")
      this.showError(error.message || "진행 중 문제가 생겼습니다. 잠시 뒤 다시 시도해 주세요.")
      this.buttonTarget.disabled = false
    }
  }

  async createDraft(description, memo) {
    const body = new FormData()
    body.append("post_draft[description]", description)
    body.append("post_draft[memo]", memo)
    const response = await fetch(this.formAction(), {
      method: "POST",
      headers: { "X-CSRF-Token": this.csrfToken, Accept: "application/json" },
      body,
    })
    const data = await response.json().catch(() => ({}))
    if (!response.ok) {
      const messages = Array.isArray(data.errors) && data.errors.length > 0 ? data.errors.join(" ") : "초안 생성에 실패했습니다."
      throw new Error(messages)
    }
    return data
  }

  async uploadImages(addUrl) {
    let done = 0
    for (const file of this.files) {
      const row = this.statusListTarget.children[done]
      const badge = row?.querySelector("[data-role=badge]")
      badge.textContent = "업로드 중"
      badge.className = "text-xs text-gray-500"

      const body = new FormData()
      body.append("file", file)
      try {
        const response = await fetch(addUrl, {
          method: "POST",
          headers: { "X-CSRF-Token": this.csrfToken, Accept: "application/json" },
          body,
        })
        const data = await response.json()
        if (!response.ok || !data.ok) throw new Error(data.message || "업로드에 실패했습니다.")
        this.addThumbnail(data.url)
        this.refreshCounter(++done)
      } catch (error) {
        if (badge) {
          badge.textContent = error.message || "네트워크 문제로 업로드하지 못했습니다."
          badge.className = "break-words text-xs font-medium text-red-600"
        }
      }
    }
    this.refreshCounter(done)
  }

  maxValue() {
    return parseInt(this.element.dataset.postDraftCreateMaxValue, 10) || 10
  }

  memoValue() {
    return this.element.querySelector("#post_draft_memo")?.value.trim() || ""
  }

  formAction() {
    return this.element.getAttribute("action")
  }

  addRow(name) {
    const row = document.createElement("li")
    row.className = "flex items-start gap-2 text-sm text-gray-700"
    const label = document.createElement("span")
    label.className = "min-w-0 break-words"
    label.textContent = name
    const badge = document.createElement("span")
    badge.setAttribute("data-role", "badge")
    badge.textContent = "대기"
    badge.className = "text-xs text-gray-400"
    row.appendChild(label)
    row.appendChild(badge)
    this.statusListTarget.appendChild(row)
  }

  addThumbnail(url) {
    const img = document.createElement("img")
    img.src = url
    img.alt = "올린 초안 사진"
    img.className = "size-20 rounded-lg border border-gray-200 object-cover"
    this.thumbnailsTarget.appendChild(img)
  }

  refreshCounter(done) {
    this.counterTarget.textContent = `${done}/${this.maxValue()}장`
  }

  showFileNote(message) {
    this.fileNoteTarget.textContent = message
    this.fileNoteTarget.classList.remove("hidden")
  }

  hideFileNote() {
    this.fileNoteTarget.classList.add("hidden")
  }

  showError(message) {
    this.descriptionErrorTarget.textContent = message
    this.descriptionErrorTarget.classList.remove("hidden")
  }

  hideError() {
    this.descriptionErrorTarget.classList.add("hidden")
  }
}
