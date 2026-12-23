(function () {
  const csrfMeta = document.querySelector("meta[name='csrf-token']")
  const csrfToken = csrfMeta ? csrfMeta.getAttribute("content") : ""

  if (!window.Phoenix || !window.LiveView || !window.LiveView.LiveSocket) {
    return
  }

  const Hooks = {
    ResetDialog: {
      mounted() {
        this.open()
      },
      updated() {
        if (!this.el.open) {
          this.open()
        }
      },
      beforeDestroy() {
        if (this.onCancel) {
          this.el.removeEventListener("cancel", this.onCancel)
        }
      },
      open() {
        if (!this.el.open) {
          this.el.showModal()
        }
        const cancel = this.el.querySelector("#cancel-reset")
        if (cancel && !this.el.contains(document.activeElement)) {
          cancel.focus()
        }
        if (!this.onCancel) {
          this.onCancel = event => {
            event.preventDefault()
            this.pushEvent("cancel_reset", {})
          }
          this.el.addEventListener("cancel", this.onCancel)
        }
      }
    }
  }

  const liveSocket = new window.LiveView.LiveSocket("/live", window.Phoenix.Socket, {
    longPollFallbackMs: 2500,
    params: { _csrf_token: csrfToken },
    hooks: Hooks
  })

  liveSocket.connect()
  window.liveSocket = liveSocket
})()
