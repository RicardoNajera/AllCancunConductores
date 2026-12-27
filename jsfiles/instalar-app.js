/**
 * All Conductor — Botón de instalar la app
 *
 * Mismo comportamiento EXACTO que el botón de All Cancún (header.js):
 *   - Píldora fija abajo al centro; siempre visible mientras no esté instalada.
 *   - Android / Chrome / Edge: instalación nativa con un toque (prompt).
 *   - Safari Mac: menú nativo (navigator.install) si existe.
 *   - Si el navegador no puede instalar: dice el motivo real (diagnose).
 *   - Si el evento aún no llega: pasos exactos según el equipo.
 *   - "No mostrar de nuevo" guarda la preferencia (isHidden/hide).
 *   - Si ya está instalada: desaparece.
 *
 * La lógica vive en ./install.js (copia del módulo de All Cancún).
 * El CSS vive en styles.css (bloque "Botón de instalar").
 */

import {
  watchInstall,
  promptInstall,
  canPrompt,
  isInstalled,
  isHidden,
  hide,
  stepsFor,
  tryNativeMenu,
  waitForPrompt,
  diagnose,
  primeInstall,
} from "./install.js";

const NOMBRE_APP = "All Conductor";

const escape = (value = "") =>
  String(value).replace(/[&<>"']/g, (char) => {
    switch (char) {
      case "&":
        return "&amp;";
      case "<":
        return "&lt;";
      case ">":
        return "&gt;";
      case '"':
        return "&quot;";
      default:
        return "&#39;";
    }
  });

const esNavidad = () => new Date().getMonth() === 11;

let iniciado = false;

export function iniciarBotonInstalar() {
  if (iniciado) return;
  iniciado = true;

  /* El navegador emite beforeinstallprompt una sola vez y muy temprano:
     hay que escuchar antes de que se pierda. */
  primeInstall();

  const raiz = document.createElement("div");
  raiz.className = "install-ui";
  raiz.innerHTML = `
    <button
      type="button"
      class="install-button${esNavidad() ? " is-navidad" : ""}"
      id="install-button"
      aria-label="Instalar ${NOMBRE_APP} en este dispositivo"
    >
      <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"
           stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
        <path d="M12 3.5v10" />
        <path d="M8 9.5l4 4 4-4" />
        <path d="M5 17.5h14" />
      </svg>
      <span class="install-button__label">Instalar ${NOMBRE_APP}</span>
      <span class="install-button__fiesta" aria-hidden="true">🎄</span>
    </button>
    <div class="install-sheet" id="install-sheet" hidden>
      <div class="install-sheet__backdrop" data-install-close></div>
      <div class="install-sheet__panel" role="dialog" aria-modal="true"
           aria-labelledby="install-title" tabindex="-1">
        <div class="install-sheet__grab" aria-hidden="true"></div>
        <h2 class="install-sheet__title" id="install-title"></h2>
        <p class="install-sheet__note" id="install-note"></p>
        <ol class="install-sheet__steps" id="install-steps"></ol>
        <p class="install-sheet__hint" id="install-hint"></p>
        <button type="button" class="install-sheet__cta" data-install-close>
          Entendido
        </button>
        <button type="button" class="install-sheet__later" id="install-later">
          No mostrar de nuevo
        </button>
      </div>
    </div>
  `;
  document.body.appendChild(raiz);

  const button = raiz.querySelector("#install-button");
  const sheet = raiz.querySelector("#install-sheet");
  const panel = raiz.querySelector(".install-sheet__panel");
  const title = raiz.querySelector("#install-title");
  const note = raiz.querySelector("#install-note");
  const steps = raiz.querySelector("#install-steps");
  const hint = raiz.querySelector("#install-hint");
  const later = raiz.querySelector("#install-later");

  const label = button.querySelector(".install-button__label");
  const icono = button.querySelector("svg");

  const ICONO_DESCARGAR =
    '<path d="M12 3.5v10"/><path d="M8 9.5l4 4 4-4"/><path d="M5 17.5h14"/>';
  const ICONO_LISTO = '<path d="M5 12.5l4.5 4.5L19 7.5"/>';
  const TEXTO_INSTALAR = `Instalar ${NOMBRE_APP}`;
  const TEXTO_INSTALADA = "App instalada · ve a tu inicio";

  /* El botón NUNCA desaparece: si la app ya está instalada, lo dice y
     recuerda que el ícono vive en la pantalla de inicio del teléfono. */
  const sync = () => {
    const puesta = isInstalled();
    button.hidden = false;
    button.classList.toggle("is-instalada", puesta);
    button.classList.toggle("is-navidad", !puesta && esNavidad());
    button.classList.toggle("is-optional-hidden", !puesta && isHidden());
    if (label) label.textContent = puesta ? TEXTO_INSTALADA : TEXTO_INSTALAR;
    if (icono) icono.innerHTML = puesta ? ICONO_LISTO : ICONO_DESCARGAR;
    button.setAttribute(
      "aria-label",
      puesta
        ? `${NOMBRE_APP} ya está instalada: búscala en la pantalla de inicio`
        : `Instalar ${NOMBRE_APP} en este dispositivo`
    );
    document.body.classList.add("tiene-instalar");
  };

  /* Hoja que se muestra cuando la app ya está instalada */
  const openInstalledSheet = () => {
    title.textContent = "Tu app ya está instalada";
    note.textContent =
      "Ve a la pantalla de inicio de tu teléfono: ahí seguro la encuentras.";
    steps.innerHTML = [
      "Cierra esta pestaña del navegador.",
      "Ve a la pantalla de inicio de tu teléfono.",
      `Toca el ícono de ${NOMBRE_APP} (el logo de la app).`,
    ]
      .map((step) => `<li>${escape(step)}</li>`)
      .join("");
    hint.textContent =
      "Si no lo ves, desliza hacia arriba en la pantalla de inicio y búscala por su nombre.";
    hint.hidden = false;
    later.hidden = true;
    sheet.hidden = false;
    void sheet.offsetWidth;
    sheet.classList.add("is-open");
    document.body.classList.add("is-install-open");
    panel.focus?.();
  };

  const openSheet = () => {
    const info = stepsFor();
    title.textContent = info.title;
    note.textContent = info.note;
    steps.innerHTML = info.steps
      .map((step) => `<li>${escape(step)}</li>`)
      .join("");
    hint.textContent = info.hint;
    hint.hidden = !info.hint;
    later.hidden = false;
    sheet.hidden = false;
    void sheet.offsetWidth; /* reflow para que corra la transición */
    sheet.classList.add("is-open");
    document.body.classList.add("is-install-open");
    panel.focus?.();
  };

  /* Reemplaza los pasos por el motivo concreto de por qué no se puede */
  const showBlocker = (blockers) => {
    title.textContent = "Aún no se puede instalar";
    note.textContent = "Esto es lo que falta:";
    steps.innerHTML = blockers
      .map((item) => `<li class="is-warning">${escape(item)}</li>`)
      .join("");
    hint.textContent = "Si ya recargaste y sigue igual, abre el sitio desde Chrome.";
    hint.hidden = false;
    later.hidden = false;
    sheet.hidden = false;
    void sheet.offsetWidth;
    sheet.classList.add("is-open");
    document.body.classList.add("is-install-open");
  };

  const closeSheet = () => {
    sheet.classList.remove("is-open");
    document.body.classList.remove("is-install-open");
    setTimeout(() => {
      sheet.hidden = true;
    }, 220);
  };

  watchInstall(sync);
  sync();

  button.addEventListener("click", async () => {
    /* 0) Si ya está instalada: decir dónde encontrarla en el teléfono. */
    if (isInstalled()) {
      openInstalledSheet();
      return;
    }
    /* 1) Chrome / Edge / Samsung Internet / Opera: prompt nativo.
       Chrome a veces entrega el evento unos ms tarde, así que esperamos. */
    await waitForPrompt(800);
    if (canPrompt()) {
      const result = await promptInstall();
      sync();
      if (result === "ok" || result === "dismissed") return;
    }
    /* 2) Safari de escritorio y navegadores con API install(). */
    if (tryNativeMenu()) return;
    /* 3) Si el navegador no ofrece instalación nativa, dilo con el motivo
       real antes de mostrar pasos que no aplican. */
    const blockers = await diagnose();
    if (blockers.length) {
      showBlocker(blockers);
      return;
    }
    /* 4) Navegador apto pero el evento aún no llega: pasos concretos. */
    openSheet();
  });

  sheet.addEventListener("click", (event) => {
    if (event.target.closest("[data-install-close]")) closeSheet();
  });

  later.addEventListener("click", () => {
    hide();
    closeSheet();
    button.classList.toggle("is-optional-hidden", !isInstalled());
  });

  document.addEventListener("keydown", (event) => {
    if (event.key === "Escape" && !sheet.hidden) closeSheet();
  });
}
