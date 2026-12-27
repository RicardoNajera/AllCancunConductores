/**
 * All Conductor — Botón de instalar la app
 *
 * Píldora fija abajo al centro, igual que en All Cancún:
 *   - Siempre visible mientras la app no esté instalada.
 *   - En diciembre se viste de Navidad (guirnalda, árbol y brillo).
 *   - Android / Chrome / Edge: instala con un toque (prompt nativo).
 *   - iPhone, iPad, Mac, Windows: abre la hoja con los pasos exactos.
 *   - Si ya está instalada: desaparece.
 *
 * El CSS vive en styles.css (bloque "Botón de instalar").
 */

const NOMBRE_APP = "All Conductor";

let promptDiferido = null;
let iniciado = false;

export const appInstalada = () =>
  window.matchMedia?.("(display-mode: standalone)")?.matches === true ||
  window.navigator.standalone === true;

const esNavidad = () => new Date().getMonth() === 11;

/* Chrome a veces entrega `beforeinstallprompt` unos ms después del toque.
   Se espera un poco antes de rendirse: instalación automática primero,
   instrucciones solo si el navegador de verdad no puede. */
function esperarPrompt(ms = 900) {
  if (promptDiferido) return Promise.resolve(true);
  return new Promise((resolve) => {
    const alLlegar = () => {
      clearTimeout(corte);
      resolve(Boolean(promptDiferido));
    };
    const corte = setTimeout(() => {
      window.removeEventListener("beforeinstallprompt", alLlegar);
      resolve(Boolean(promptDiferido));
    }, ms);
    window.addEventListener("beforeinstallprompt", alLlegar, { once: true });
  });
}

function pasosParaEsteEquipo() {
  const ua = navigator.userAgent;
  const ios =
    /iPad|iPhone|iPod/.test(ua) ||
    (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);
  const android = /Android/.test(ua);

  if (ios) {
    return {
      titulo: "Instalar en tu iPhone o iPad",
      nota: "Toma 10 segundos y no necesita App Store.",
      pasos: [
        "Abre esta página en Safari.",
        "Toca el botón Compartir (el cuadro con la flecha hacia arriba).",
        'Baja y elige "Agregar a pantalla de inicio".',
        'Toca "Agregar" arriba a la derecha. Listo.',
      ],
      pista: "Si no ves Compartir, asegúrate de estar en Safari y no en Chrome.",
    };
  }
  if (android) {
    return {
      titulo: "Instalar en tu Android",
      nota: "Chrome y Edge lo hacen solos.",
      pasos: [
        "Toca el menú de tres puntos arriba a la derecha.",
        'Elige "Instalar aplicación" o "Agregar a pantalla principal".',
        "Confirma. Ya aparece como app.",
      ],
      pista: "Si no aparece la opción, abre la página en Chrome.",
    };
  }
  return {
    titulo: "Instalar en tu computadora",
    nota: "Chrome y Edge.",
    pasos: [
      "Mira la barra de direcciones: aparece un icono de instalar a la derecha.",
      `O abre el menú de tres puntos y elige "Instalar ${NOMBRE_APP}".`,
      "Se abre como app aparte, con su propio ícono.",
    ],
    pista: "Si usas Firefox, no hay instalación: usa Chrome o Edge.",
  };
}

export function iniciarBotonInstalar() {
  if (iniciado) return;
  iniciado = true;

  const raiz = document.createElement("div");
  raiz.className = "install-ui";
  raiz.innerHTML = `
    <button
      type="button"
      class="install-pill${esNavidad() ? " is-navidad" : ""}"
      id="installPill"
      aria-label="Instalar ${NOMBRE_APP} en este dispositivo"
    >
      <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9"
           stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
        <path d="M12 3.5v10" />
        <path d="M8 9.5l4 4 4-4" />
        <path d="M5 17.5h14" />
      </svg>
      <span class="install-pill__label">Instalar ${NOMBRE_APP}</span>
      <span class="install-pill__fiesta" aria-hidden="true">🎄</span>
    </button>
    <div class="install-sheet" id="installSheet" hidden>
      <div class="install-sheet__backdrop" data-install-cerrar></div>
      <div class="install-sheet__panel" role="dialog" aria-modal="true"
           aria-labelledby="installSheetTitle" tabindex="-1">
        <div class="install-sheet__grab" aria-hidden="true"></div>
        <h2 class="install-sheet__title" id="installSheetTitle"></h2>
        <p class="install-sheet__note" id="installSheetNote"></p>
        <ol class="install-sheet__steps" id="installSheetSteps"></ol>
        <p class="install-sheet__hint" id="installSheetHint"></p>
        <button type="button" class="install-sheet__cta" data-install-cerrar>Entendido</button>
      </div>
    </div>
  `;
  document.body.appendChild(raiz);

  const pill = raiz.querySelector("#installPill");
  const sheet = raiz.querySelector("#installSheet");
  const panel = sheet.querySelector(".install-sheet__panel");
  const titulo = raiz.querySelector("#installSheetTitle");
  const nota = raiz.querySelector("#installSheetNote");
  const pasos = raiz.querySelector("#installSheetSteps");
  const pista = raiz.querySelector("#installSheetHint");

  /* La píldora existe ⇔ la app no está instalada. El body lleva la clase
     para que el contenido reserve su espacio abajo. */
  const sincronizar = () => {
    const puesta = appInstalada();
    pill.hidden = puesta;
    document.body.classList.toggle("tiene-instalar", !puesta);
  };

  const abrirHoja = () => {
    const info = pasosParaEsteEquipo();
    titulo.textContent = info.titulo;
    nota.textContent = info.nota;
    pasos.innerHTML = info.pasos.map((p) => `<li>${p}</li>`).join("");
    pista.textContent = info.pista || "";
    pista.hidden = !info.pista;
    sheet.hidden = false;
    void sheet.offsetWidth; /* reflow para que corra la transición */
    sheet.classList.add("is-open");
    panel.focus?.();
  };

  const cerrarHoja = () => {
    sheet.classList.remove("is-open");
    setTimeout(() => {
      sheet.hidden = true;
    }, 220);
  };

  window.addEventListener("beforeinstallprompt", (evento) => {
    /* Sin preventDefault el navegador pone su propio banner y no se puede
       lanzar desde nuestro botón. */
    evento.preventDefault();
    promptDiferido = evento;
    sincronizar();
  });

  window.addEventListener("appinstalled", () => {
    promptDiferido = null;
    sincronizar();
  });

  window.matchMedia?.("(display-mode: standalone)")?.addEventListener?.("change", sincronizar);

  pill.addEventListener("click", async () => {
    /* 0) Se espera el prompt nativo si viene en camino (Chrome lo emite tarde). */
    await esperarPrompt(900);
    /* 1) Chrome / Edge / Samsung Internet: instalación nativa y automática. */
    if (promptDiferido) {
      promptDiferido.prompt();
      try {
        await promptDiferido.userChoice;
      } catch {
        /* el usuario cerró el diálogo */
      }
      promptDiferido = null;
      sincronizar();
      return;
    }
    /* 2) Safari de escritorio con API install(). */
    if (typeof navigator.install === "function") {
      try {
        navigator.install({ preferRelatedApplications: false });
        return;
      } catch {
        /* sigue con los pasos */
      }
    }
    /* 3) Pasos exactos según el equipo. */
    abrirHoja();
  });

  sheet.addEventListener("click", (evento) => {
    if (evento.target.closest("[data-install-cerrar]")) cerrarHoja();
  });

  document.addEventListener("keydown", (evento) => {
    if (evento.key === "Escape" && !sheet.hidden) cerrarHoja();
  });

  sincronizar();
}
