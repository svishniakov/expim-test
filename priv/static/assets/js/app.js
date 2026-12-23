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
    },
    OnboardingPointer: {
      mounted() {
        const card = this.el.querySelector("#onboarding-hint")
        const openBtn = this.el.querySelector("#onboarding-open")
        const guideBtn = document.getElementById("guide")

        this.position = () => {
          if (!card || !guideBtn) return
          const rect = guideBtn.getBoundingClientRect()
          if (!rect.width) return
          const margin = 12
          const cardWidth = card.offsetWidth
          const center = rect.left + rect.width / 2
          const left = Math.max(
            margin,
            Math.min(center - cardWidth / 2, window.innerWidth - cardWidth - margin)
          )
          const top = Math.min(rect.bottom + 14, Math.max(margin, window.innerHeight - card.offsetHeight - margin))
          const arrowX = Math.max(22, Math.min(center - left, cardWidth - 22))

          card.classList.add("positioned")
          card.style.left = `${Math.round(left)}px`
          card.style.top = `${Math.round(top)}px`
          card.style.setProperty("--arrow-x", `${Math.round(arrowX)}px`)
        }

        this.onKeydown = event => {
          if (event.key === "Escape") this.pushEvent("dismiss_onboarding", {})
        }

        this.onDismissLink = () => {
          this.pushEvent("dismiss_onboarding", {})
        }

        window.addEventListener("resize", this.position)
        window.addEventListener("scroll", this.position, { passive: true })
        window.addEventListener("keydown", this.onKeydown)
        if (openBtn) openBtn.addEventListener("click", this.onDismissLink)
        if (guideBtn) guideBtn.addEventListener("click", this.onDismissLink)
        this.openBtn = openBtn
        this.guideBtn = guideBtn

        requestAnimationFrame(this.position)
      },
      updated() {
        if (this.position) this.position()
      },
      destroyed() {
        window.removeEventListener("resize", this.position)
        window.removeEventListener("scroll", this.position)
        window.removeEventListener("keydown", this.onKeydown)
        if (this.openBtn) this.openBtn.removeEventListener("click", this.onDismissLink)
        if (this.guideBtn) this.guideBtn.removeEventListener("click", this.onDismissLink)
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
