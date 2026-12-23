(function () {
  const csrfMeta = document.querySelector("meta[name='csrf-token']")
  const csrfToken = csrfMeta ? csrfMeta.getAttribute("content") : ""

  if (!window.Phoenix || !window.LiveView || !window.LiveView.LiveSocket) {
    return
  }

  const liveSocket = new window.LiveView.LiveSocket("/live", window.Phoenix.Socket, {
    longPollFallbackMs: 2500,
    params: { _csrf_token: csrfToken }
  })

  liveSocket.connect()
  window.liveSocket = liveSocket
})()
