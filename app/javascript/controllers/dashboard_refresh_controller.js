import { Controller } from "@hotwired/stimulus"

// 대시보드 부분 갱신(PRD 9.2) — src 없는 프레임의 내용을 fetch로 직접 교체.
// 60초마다 /dashboard_live를 fetch해 turbo-frame#dashboard_live 내용만 파싱·교체한다.
// 실패 시 아무것도 교체하지 않는다(기존 화면 유지 — 프레임 빔 원천 차단).
// 백그라운드 탭에서는 갱신을 건너뛰어 불필요한 요청을 막는다.
// 운영자가 프레임 안에서 입력 중(수정 textarea·details 펼침)이면 갱신을 건너뛴다(RPL-011).
// GET이라 CSRF·쿠키 고려 불필요(fetch 기본 same-origin 자격 포함).
export default class extends Controller {
  static targets = ["frame"]

  connect() {
    this.timer = setInterval(() => {
      if (document.hidden) return
      this.refresh()
    }, 60000)
  }

  disconnect() {
    clearInterval(this.timer)
  }

  async refresh() {
    // 운영자가 프레임 안에서 입력·수정 중이면 이번 틱을 건너뛴다(미저장 초안 보호 — RPL-011).
    if (this.frameTarget.contains(document.activeElement) || this.frameTarget.querySelector("details[open]")) return
    try {
      const response = await fetch("/dashboard_live", { headers: { Accept: "text/html" } })
      if (!response.ok) return // 실패 시 기존 화면 유지
      const html = await response.text()
      const parsed = new DOMParser().parseFromString(html, "text/html")
      const fresh = parsed.querySelector("turbo-frame#dashboard_live")
      if (fresh) this.frameTarget.innerHTML = fresh.innerHTML
    } catch (error) {
      // 네트워크 실패 시에도 기존 화면을 유지한다(사라짐 원천 차단 — 9.2)
    }
  }
}
