/* wikimusic - the free music knowledge encyclopaedia
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
*/

/// The page's own analytics, told to an endpoint the page names.
///
/// It is one script with one contract: the `<script>` element that carries it
/// says where the events go (`data-endpoint'), which site they belong to
/// (`data-domain') and how often a reader who is still reading is counted
/// (`data-interval'), and everything else is read off the page as it is.  A
/// page that says nothing falls back to the service's own address and to the
/// host it is being read on.

type EventName = "page-view" | "heartbeat" | "visibility-change";

type EventPayload = {
  domain: string;
  name: EventName;
  sessionId: string;
  userAgent: string;
  url: string;
  referrer: string | null;
  screenWidth: number;
  screenHeight: number;
  language: string;
};

(function () {
  // Ensure strict casting of the script element
  const scriptTag: HTMLScriptElement | null =
    (document.currentScript instanceof HTMLScriptElement
      ? document.currentScript
      : null) || document.querySelector('script[src*="symbanta"]');

  // Read config options from the <script> tag attributes
  const SYMBANTA_ENDPOINT =
    scriptTag?.getAttribute("data-endpoint") ||
    "https://api.symbanta.jointhefreeworld.org/v1/events/register";
  const DOMAIN_NAME =
    scriptTag?.getAttribute("data-domain") || window.location.hostname;

  // Safer integer parsing to avoid NaN bypassing the default fallback
  const rawInterval = scriptTag?.getAttribute("data-interval");
  const parsedInterval = rawInterval ? parseInt(rawInterval, 10) : NaN;
  const HEARTBEAT_INTERVAL_MS =
    Number.isNaN(parsedInterval) || parsedInterval <= 0 ? 4000 : parsedInterval;

  /// `crypto.randomUUID()' is only available in secure contexts (HTTPS).  This
  /// provides a safe fallback if it is missing.
  const generateUUID = (): string => {
    if (typeof crypto !== "undefined" && crypto.randomUUID) {
      return crypto.randomUUID();
    }
    return "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx".replace(/[xy]/g, (c) => {
      const r = (Math.random() * 16) | 0;
      const v = c === "x" ? r : (r & 0x3) | 0x8;
      return v.toString(16);
    });
  };

  // Get or create a session ID limited to current tab lifecycle.  A browser
  // that refuses storage -- cookies blocked, a partitioned frame -- throws on
  // the read, and the id it throws for is this page's own rather than the
  // script's last line: the first event is worth more than the id naming it.
  let sessionId = generateUUID();
  try {
    const storedSessionId = sessionStorage.getItem("symbanta_session_id");
    if (storedSessionId) {
      sessionId = storedSessionId;
    } else {
      sessionStorage.setItem("symbanta_session_id", sessionId);
    }
  } catch {
    // The id this page made is the one it reports with.
  }

  /// Constructs the payload object
  const createPayload = (eventName: EventName): EventPayload => ({
    domain: DOMAIN_NAME,
    name: eventName,
    sessionId: sessionId,
    userAgent: navigator.userAgent,
    url: window.location.href,
    referrer: document.referrer || null,
    screenWidth: window.screen.width,
    screenHeight: window.screen.height,
    language: navigator.language,
  });

  /// Transmits the event to the endpoint
  const sendEvent = (eventName: EventName): void => {
    try {
      const payload = createPayload(eventName);
      const blob = new Blob([JSON.stringify(payload)], {
        type: "application/json",
      });

      let queued = false;

      // Feature detect sendBeacon (not available in some older browsers or strict webviews)
      if (typeof navigator.sendBeacon === "function") {
        queued = navigator.sendBeacon(SYMBANTA_ENDPOINT, blob);
      }

      // Fallback to fetch if sendBeacon is unavailable or fails
      if (!queued && typeof fetch === "function") {
        fetch(SYMBANTA_ENDPOINT, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(payload),
          keepalive: true,
        }).catch(() => {
          /* Fail silently */
        });
      }
    } catch (error) {
      // Prevent analytics errors from breaking the host page
      console.warn("Symbanta analytics error:", error);
    }
  };

  // Initial page view
  sendEvent("page-view");

  // Periodic heartbeat (only when tab is visible)
  setInterval(() => {
    if (document.visibilityState === "visible") {
      sendEvent("heartbeat");
    }
  }, HEARTBEAT_INTERVAL_MS);

  // Final heartbeat when tab/page is hidden or closed
  document.addEventListener("visibilitychange", () => {
    if (document.visibilityState === "hidden") {
      sendEvent("visibility-change");
    }
  });
})();
