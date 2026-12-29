import { Controller } from "@hotwired/stimulus"

// 초안 사진 순차 업로드(9.7) — 파일을 선택하면 한 장씩 fetch POST로 올려
// 모바일 대용량 동시 업로드 타임아웃을 피한다. 장별 상태(대기/업로드 중/완료/실패+재시도)를 표시하고
// 서버 응답의 url로 썸네일을 바로 붙인다. Turbo Drive는 꺼져 있어 CSRF 토큰을 직접 실어 보낸다.
export default class extends Controller {
  static targets = ["input", "statusList", "thumbnails", "note", "counter"]
  static values = { addUrl: String, max: Number }

  connect() {
    this.csrfToken = document.querySelector('meta[name="csrf-token"]')?.content
    this.doneCount = this.thumbnailsTarget.querySelectorAll("img").length
    this.refreshNote()
  }

  // file input change — 선택 즉시 업로드 시작. 초과분은 차단 안내.
  async upload(event) {
    const files = Array.from(event.target.files || [])
    event.target.value = ""
    if (files.length === 0) return

    const remaining = this.maxValue - this.doneCount
    if (remaining <= 0) {
      this.showNote(`사진은 최대 ${this.maxValue}장까지 올릴 수 있습니다.`)
      return
    }
    if (files.length > remaining) {
      this.showNote(`사진은 최대 ${this.maxValue}장까지 — 초과한 ${files.length - remaining}장은 올리지 않았습니다.`)
    }

    for (const file of files.slice(0, remaining)) {
      const row = this.addRow(file.name)
      await this.uploadOne(file, row)
    }
    this.refreshNote()
  }

  async uploadOne(file, row) {
    const badge = row.querySelector("[data-role=badge]")
    badge.textContent = "업로드 중"
    badge.className = "text-xs text-gray-500"

    const body = new FormData()
    body.append("file", file)
    try {
      const response = await fetch(this.addUrlValue, {
        method: "POST",
        headers: { "X-CSRF-Token": this.csrfToken, Accept: "application/json" },
        body,
      })
      const data = await response.json()
      if (response.ok && data.ok) {
        this.doneCount += 1
        badge.textContent = "완료"
        badge.className = "text-xs font-medium text-green-700"
        this.addThumbnail(data.url)
        this.refreshCounter()
        this.refreshNote()
      } else {
        this.markFailed(row, badge, file, data.message || "업로드에 실패했습니다.")
      }
    } catch {
      this.markFailed(row, badge, file, "네트워크 문제로 업로드하지 못했습니다.")
    }
  }

  markFailed(row, badge, file, message) {
    badge.textContent = message
    badge.className = "break-words text-xs font-medium text-red-600"
    const retry = document.createElement("button")
    retry.type = "button"
    retry.textContent = "다시 시도"
    retry.className = "ml-1 text-xs font-medium text-indigo-600 underline"
    retry.addEventListener("click", () => { this.uploadOne(file, row) })
    badge.appendChild(retry)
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
    return row
  }

  addThumbnail(url) {
    const img = document.createElement("img")
    img.src = url
    img.alt = "올린 초안 사진"
    img.className = "size-20 rounded-lg border border-gray-200 object-cover"
    this.thumbnailsTarget.appendChild(img)
  }

  showNote(message) {
    if (this.hasNoteTarget) {
      this.noteTarget.textContent = message
      this.noteTarget.classList.remove("hidden")
    }
  }

  // "N/10장" 카운터 실시간 갱신 — 서버 렌더 고정 텍스트라 업로드 중 화면에서 0장으로 보이던 실측 결함.
  // 실패 시 doneCount가 변하지 않으므로 호출하지 않는다.
  refreshCounter() {
    if (this.hasCounterTarget) {
      this.counterTarget.textContent = `${this.doneCount}/${this.maxValue}장`
    }
  }

  refreshNote() {
    if (!this.hasNoteTarget) return
    if (this.doneCount >= this.maxValue) {
      this.showNote(`사진 ${this.maxValue}장을 모두 올렸습니다.`)
    } else {
      this.noteTarget.classList.add("hidden")
    }
  }
}
