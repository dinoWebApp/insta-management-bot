// 인스타 댓글 봇 서비스 워커(PRD 13.4) — 같은 오리진 GET 요청만 캐시한다.
// /assets/*(digest URL)는 cache-first, 화면 이동(navigation)은 network-first.
// POST·/up·로그인·외부 오리진은 캐시하지 않는다. 비밀값을 두지 않는다(SEC-004).
// PWA 재시작 시 OS가 start_url("/")로 열어도 마지막 화면(last_path)으로 되돌린다(13.4 시작 화면 복원).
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

  // ④ 화면 이동 — start_url("/")은 마지막 화면으로 되돌리고(13.4, referrer 없는 시작만), 그 외 network-first.
  if (request.mode === "navigate") {
    if (path === "/") {
      event.respondWith(restoreLastPath(request));
      return;
    }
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

// 시작 화면 복원(13.4) — 페이지가 기록한 마지막 경로가 "/"가 아니면 그쪽으로 되돌린다.
// redirect 응답은 캐시에 넣지 않는다. 기록이 없거나 실패하면 기존 network-first로 통과한다.
// 복원 대상은 주소창 직접 접근·PWA 시작(referrer 없음)만이다 — 같은 오리진 문서가 referrer인
// 요청(화면 안 링크·Turbo visit·새로고침)은 그대로 통과시킨다. 헤더 비의존이라 모든 브라우저에서 동작한다.
async function restoreLastPath(request) {
  let referrerOrigin = "";
  try { referrerOrigin = new URL(request.referrer).origin; } catch (e) { /* referrer 없음 */ }
  if (referrerOrigin === self.location.origin) {
    return networkFirstNavigation(request);
  }
  // Turbo Frame 요청(표준 헤더 Turbo-Frame)은 절대 복원하지 않는다(13.4) —
  // iOS Safari에서 프레임 fetch의 referrer가 비어 복원 302가 나면 프레임이 빈다(운영 실측).
  if (request.headers.get("Turbo-Frame")) {
    return networkFirstNavigation(request);
  }
  const lastPath = await idbGet("last_path");
  if (lastPath && lastPath !== "/") {
    return Response.redirect(new URL(lastPath, self.location.origin), 302);
  }
  return networkFirstNavigation(request);
}

// IndexedDB(DB "imb-nav", store "kv") — SW에서 localStorage는 쓸 수 없다. 예외 시 안전 실패.
function idbOpen() {
  return new Promise((resolve, reject) => {
    const open = indexedDB.open("imb-nav", 1);
    open.onupgradeneeded = () => open.result.createObjectStore("kv");
    open.onsuccess = () => resolve(open.result);
    open.onerror = () => reject(open.error);
  });
}

async function idbGet(key) {
  try {
    const db = await idbOpen();
    return await new Promise((resolve, reject) => {
      const tx = db.transaction("kv", "readonly").objectStore("kv").get(key);
      tx.onsuccess = () => resolve(tx.result);
      tx.onerror = () => reject(tx.error);
    });
  } catch (error) {
    return undefined;
  }
}
