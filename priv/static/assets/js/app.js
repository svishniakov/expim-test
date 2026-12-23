(function () {
  const csrfMeta = document.querySelector("meta[name='csrf-token']")
  const csrfToken = csrfMeta ? csrfMeta.getAttribute("content") : ""

  if (!window.Phoenix || !window.LiveView || !window.LiveView.LiveSocket) {
    return
  }

  function positionTicks() {
    for (const area of document.querySelectorAll(".sync-area")) {
      const label = area.querySelector(".chosen-label")
      if (!label) continue
      const bounds = label.getBoundingClientRect()
      let edge = -Infinity
      for (const tick of area.querySelectorAll(".date-axis span")) {
        const rect = tick.getBoundingClientRect()
        if (!rect.width) continue
        const blocked = rect.right > bounds.left - 7 && rect.left < bounds.right + 7
        const hidden = blocked || rect.left < edge + 6
        tick.style.visibility = hidden ? "hidden" : "visible"
        if (!hidden) edge = rect.right
      }
    }
  }

  function pickDay(event) {
    const input = event.currentTarget
    const rect = input.getBoundingClientRect()
    const first = Number(input.min)
    const count = Number(input.max) - first + 1
    const index = Math.floor(((event.clientX - rect.left) * count) / rect.width)
    const day = String(first + Math.min(count - 1, Math.max(0, index)))

    if (input.value !== day) {
      input.value = day
      input.dispatchEvent(new Event("input", { bubbles: true }))
    }
  }

  const Hooks = {
    Modal: {
      mounted() {
        this.opener = document.activeElement ? document.activeElement.id : ""
        this.onCancel = event => {
          event.preventDefault()
          this.pushEvent("close_dialog", {})
        }
        this.el.addEventListener("cancel", this.onCancel)
        if (!this.el.open) this.el.showModal()
      },
      destroyed() {
        const opener = this.opener && document.getElementById(this.opener)
        const active = document.activeElement
        if (opener && (!active || active === document.body)) {
          opener.focus({ preventScroll: true })
        }
      }
    },
    DayPicker: {
      mounted() {
        this.el.addEventListener("pointerdown", event => {
          event.preventDefault()
          this.el.setPointerCapture(event.pointerId)
          this.el.focus({ preventScroll: true })
          pickDay(event)
        })
        this.el.addEventListener("pointermove", event => {
          const hovering = event.pointerType === "mouse" && this.el.hasAttribute("data-hover")
          if (hovering || this.el.hasPointerCapture(event.pointerId)) pickDay(event)
        })
      }
    },
    Ticks: {
      mounted() {
        this.onResize = () => positionTicks()
        window.addEventListener("resize", this.onResize)
        document.fonts.ready.then(positionTicks)
        positionTicks()
      },
      updated() {
        positionTicks()
      },
      destroyed() {
        window.removeEventListener("resize", this.onResize)
      }
    }
  }

  window.addEventListener("phx:focus", event => {
    const target = document.getElementById(event.detail.id)
    if (target) target.focus({ preventScroll: true })
    if (event.detail.top) window.scrollTo(0, 0)
  })

  window.addEventListener("app:reveal", event => {
    event.target.focus({ preventScroll: true })
    event.target.scrollIntoView({ block: "start" })
  })

  const liveSocket = new window.LiveView.LiveSocket("/live", window.Phoenix.Socket, {
    longPollFallbackMs: 2500,
    params: { _csrf_token: csrfToken },
    hooks: Hooks
  })

  liveSocket.connect()
  window.liveSocket = liveSocket
})()
