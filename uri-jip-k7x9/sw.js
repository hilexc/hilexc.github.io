"use strict";
/* 우리집 캘린더 웹 푸시 서비스워커.
   index.html과 같은 폴더(uri-jip-k7x9/)에 있어 스코프가 그 폴더 아래로 잡힌다.
   fetch 핸들러가 없어 페이지를 캐시하지 않는다 (최신 버전 교체 흐름과 충돌 없음). */

self.addEventListener("install", function () {
  self.skipWaiting();
});

self.addEventListener("activate", function (event) {
  event.waitUntil(self.clients.claim());
});

self.addEventListener("push", function (event) {
  var data = {};
  try {
    data = event.data ? event.data.json() : {};
  } catch (e) {
    try { data = { body: event.data.text() }; } catch (e2) { data = {}; }
  }
  var title = data.title || "우리집 캘린더";
  var options = {
    body: data.body || "새 소식이 있어요.",
    icon: "icon.svg",
    badge: "icon.svg",
    tag: data.tag || "uri-jip",
    renotify: true,
    data: { url: data.url || "./index.html" }
  };
  event.waitUntil(self.registration.showNotification(title, options));
});

self.addEventListener("notificationclick", function (event) {
  event.notification.close();
  var target = new URL(
    (event.notification.data && event.notification.data.url) || "./index.html",
    self.registration.scope
  ).href;
  event.waitUntil(
    self.clients
      .matchAll({ type: "window", includeUncontrolled: true })
      .then(function (list) {
        for (var i = 0; i < list.length; i++) {
          var client = list[i];
          if (client.url.indexOf(self.registration.scope) === 0 && "focus" in client) {
            return client.focus();
          }
        }
        if (self.clients.openWindow) return self.clients.openWindow(target);
        return null;
      })
  );
});

/* 브라우저가 구독을 교체하면 같은 공개키로 다시 구독해 둔다.
   새 endpoint의 DB 행 갱신은 앱을 열어 알림 버튼에서 '선택 저장'을 누르면 된다. */
self.addEventListener("pushsubscriptionchange", function (event) {
  var key =
    event.oldSubscription && event.oldSubscription.options
      ? event.oldSubscription.options.applicationServerKey
      : null;
  if (!key) return;
  event.waitUntil(
    self.registration.pushManager
      .subscribe({ userVisibleOnly: true, applicationServerKey: key })
      .catch(function () {})
  );
});
