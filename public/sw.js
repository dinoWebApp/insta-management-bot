// 인스타 댓글 봇 서비스 워커(PRD 13.4) — 같은 오리진 GET 요청만 캐시한다.
// /assets/*(digest URL)는 cache-first, 화면 이동(navigation)은 network-first.
// POST·/up·로그인·외부 오리진은 캐시하지 않는다. 비밀값을 두지 않는다(SEC-004).
const CACHE_NAME = "imb-static-v1";

// 캐시하지 않고 그대로 통과하는 경로(가용성 확인·인증 흐름).
const BYPASS_PREFIXES = ["/up", "/login", "/session"];

self.addEventListener("install", (event) => {
  // 선캐시 없이 활성화만 한다 — 첫 방문 화면이 캐시되지 않은 채로 시작한다.
  self.skipWaiting();
});

self.addEventListener("activate", (event) => {
  event.waitUntil(
    (async () => {
      const names = await caches.keys();
      await Promise.all(names.filter((name) => name !== CACHE_NAME).map((name) => caches.delete(name)));
      await self.clients.claim();
    })()
  );
});

self.addEventListener("fetch", (event) => {
  const request = event.request;

  // ① 같은 오리진 GET만 다룬다 — 나머지는 인터셉트하지 않는다.
  if (request.method !== "GET" || new URL(request.url).origin !== self.location.origin) {
    return;
  }

  const path = new URL(request.url).pathname;

  // ② 가용성 확인·로그인 관련 경로는 캐시하지 않고 그대로 통과한다.
  if (BYPASS_PREFIXES.some((prefix) => path === prefix || path.startsWith(prefix + "/"))) {
    return;
  }

  // ③ 정적 자산(digest URL) — cache-first.
  if (path.startsWith("/assets/")) {
    event.respondWith(cacheFirst(request));
    return;
  }

  // ④ 화면 이동 — network-first(오프라인이면 캐시된 마지막 화면).
  if (request.mode === "navigate") {
    event.respondWith(networkFirstNavigation(request));
  }
});

async function cacheFirst(request) {
  const cached = await caches.match(request);
  if (cached) return cached;
  const response = await fetch(request);
  if (response.status === 200) {
    const cache = await caches.open(CACHE_NAME);
    await cache.put(request, response.clone());
  }
  return response;
}

async function networkFirstNavigation(request) {
  try {
    const response = await fetch(request);
    if (response.ok) {
      const cache = await caches.open(CACHE_NAME);
      await cache.put(request, response.clone());
    }
    return response;
  } catch (error) {
    const cached = await caches.match(request);
    if (cached) return cached;
    throw error;
  }
}
