import { Controller } from "@hotwired/stimulus";

// Active filters are serialized as hidden inputs so a search submit still
// keeps them while the lazy filter popover is closed. Once the popover's real
// inputs load, drop the fallbacks so submitting does not send each filter
// twice.
export default class extends Controller {
  clear() {
    this.element
      .querySelectorAll("[data-transaction-filter-fallback]")
      .forEach((input) => input.remove());
  }
}
