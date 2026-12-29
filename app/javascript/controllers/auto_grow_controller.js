import { Controller } from "@hotwired/stimulus"

// textarea 자동 확장 — 긴 캡션 초안이 고정 높이에서 스크롤로 잘리는 실측 불편 해소.
// 입력마다 auto → scrollHeight로 늘리고 600px 상한(넘으면 내부 스크롤). connect()에서도 한 번 맞춘다.
export default class extends Controller {
  connect() {
    this.resize()
  }

  resize() {
    const el = this.element
    el.style.height = "auto"
    el.style.height = `${Math.min(el.scrollHeight, 600)}px`
    el.style.overflowY = el.scrollHeight > 600 ? "auto" : "hidden"
  }
}
