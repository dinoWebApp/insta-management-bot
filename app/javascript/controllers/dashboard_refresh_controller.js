import { Controller } from "@hotwired/stimulus"

// 대시보드 부분 갱신(PRD 9.2) — 페이지 전체 새로고침 없이 Turbo Frame 내용만 60초마다 다시 읽는다.
// Turbo refresh 속성은 morph 전용이라 주기 갱신 기능이 없어 Stimulus 타이머로 구현한다.
// 백그라운드 탭에서는 갱신을 건너뛰어 불필요한 요청을 막는다.
export default class extends Controller {
  static targets = ["frame"]

  connect() {
    this.timer = setInterval(() => {
      if (document.hidden) return
      this.frameTarget.reload()
    }, 60000)
  }

  disconnect() {
    clearInterval(this.timer)
  }
}
