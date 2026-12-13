# AnyPlay для Samsung (Tizen)

Оболонка: відкриває веб-версію AnyPlay з сервера в режимі телевізора (`?tv=1`), тож нові функції приходять
без перевстановлення. Керування пультом — `webapp/anyplay/tv.js` у репозиторії бота; гра — `watch.html` (WebRTC,
геймпад DualSense, підключений до телевізора по Bluetooth).

Збірка: `zip -r AnyPlay.wgt config.xml index.html icon.png`, підпис сертифікатом Samsung під DUID телевізора.
