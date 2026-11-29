/**
 * All Conductor — Trazas forenses
 *
 * Deja en la consola del navegador un registro de TODO lo que pasa en el
 * flujo de un viaje: sesión, ficha del conductor, llamadas a Supabase,
 * realtime, polling y errores. Sirve para diagnosticar en producción sin
 * acceso a la base de datos.
 *
 *   diagnostico()                  resumen del estado actual
 *   diagnostico.log()              todas las trazas
 *   diagnostico.filtro("[viaje]")  solo un área
 *   diagnostico.copiar()           copia el informe al portapapeles
 *   diagnostico.descargar()        guarda un .json
 *   diagnostico.limpiar()          vacía el registro
 *
 * Las trazas se emiten con prefijos estables ([sb], [ficha], [viaje],
 * [rt], [poll], ...) para poder filtrar la consola escribiendo el prefijo.
 */

const MAX_EVENTOS = 600;
const T0 = performance.now();

const eventos = [];
const oyentes = new Set();

export const APP = "conductor";

/** Marca de tiempo relativa (ms desde que abrió la app) + reloj real. */
function sello() {
  const entrada = performance.getEntriesByType("navigation")[0];
  return {
    ms: Math.round(performance.now() - T0),
    hora: new Date().toTimeString().slice(0, 8),
    sw: Boolean(navigator.serviceWorker?.controller),
    entrada: entrada?.type || "navigate",
  };
}

/** Quita claves sensibles antes de guardar un dato en el registro. */
function seguro(valor, nivel = 0) {
  if (nivel > 4) return "…";
  if (valor == null) return valor;
  if (valor instanceof Error) {
    return {
      mensaje: valor.message,
      stack: (valor.stack || "").split("\n").slice(0, 3).join("\n"),
    };
  }
  if (Array.isArray(valor)) return valor.slice(0, 20).map((v) => seguro(v, nivel + 1));
  if (typeof valor === "object") {
    const salida = {};
    for (const [k, v] of Object.entries(valor)) {
      if (/key|token|secret|password|authorization|apikey/i.test(k)) salida[k] = "«oculto»";
      else salida[k] = seguro(v, nivel + 1);
    }
    return salida;
  }
  if (typeof valor === "string" && valor.length > 240) return valor.slice(0, 240) + "…";
  return valor;
}

/** Registra un evento y lo escribe en la consola. */
export function traza(area, evento, datos = null) {
  const item = { ...sello(), area, evento, datos: seguro(datos) };
  eventos.push(item);
  if (eventos.length > MAX_EVENTOS) eventos.shift();
  oyentes.forEach((fn) => {
    try {
      fn(item);
    } catch {
      /* un oyente roto no debe romper la app */
    }
  });

  const etiqueta = `%c${area}%c ${evento}`;
  if (item.datos) console.log(etiqueta, "color:#e70;font-weight:bold", "", item.datos);
  else console.log(etiqueta, "color:#e70;font-weight:bold", "");
  return item;
}

/* ---------- Sesión y ficha ---------- */

let sesionActual = null;
let fichaActual = null;

export function fijarSesion(session) {
  const previo = sesionActual?.user?.id || null;
  sesionActual = session || null;
  const uid = session?.user?.id || null;
  if (previo !== uid) {
    traza("[sesion]", uid ? "inicio" : "fin", {
      uid: uid ? uid.slice(0, 8) + "…" : null,
      email: session?.user?.email || null,
    });
  }
}

export const leerSesion = () => sesionActual;

/** Guarda la ficha para que el resumen diga si puede recibir viajes. */
export function fijarFicha(ficha) {
  fichaActual = ficha || null;
  traza("[ficha]", ficha ? "cargada" : "sin ficha", {
    id: ficha?.id ? ficha.id.slice(0, 8) + "…" : null,
    estado: ficha?.estado || null,
    vehiculo: ficha?.vehiculo || null,
    enLinea: ficha?.en_linea ?? null,
    puedeRecibir: Boolean(ficha && ficha.estado === "aprobado"),
  });
}

/* ---------- Errores no controlados ---------- */

export function capturarErrores() {
  window.addEventListener("error", (e) => {
    traza("[error]", "excepcion", {
      mensaje: e.message,
      archivo: (e.filename || "").split("/").pop(),
      linea: e.lineno,
      columna: e.colno,
    });
  });

  window.addEventListener("unhandledrejection", (e) => {
    const r = e.reason;
    traza("[error]", "promesa-rechazada", {
      mensaje: r?.message || String(r),
      origen: (r?.stack || "").split("\n")[1]?.trim() || null,
    });
  });
}

/* ---------- Resumen ---------- */

export function resumen() {
  const cuenta = (area) => eventos.filter((e) => e.area === area).length;
  const errores = eventos.filter((e) => e.area === "[error]");
  const ultimoViaje = [...eventos].reverse().find((e) => e.datos?.viajeId);

  return {
    app: APP,
    cuando: new Date().toISOString(),
    url: location.href,
    sesion: sesionActual
      ? { email: sesionActual.user.email, uid: sesionActual.user.id.slice(0, 8) + "…" }
      : "SIN SESIÓN",
    ficha: fichaActual
      ? {
          estado: fichaActual.estado,
          vehiculo: fichaActual.vehiculo,
          enLinea: fichaActual.en_linea,
          puedeRecibir: fichaActual.estado === "aprobado",
        }
      : "SIN FICHA",
    sw: navigator.serviceWorker?.controller?.scriptURL?.split("/").pop() || "sin controlador",
    eventos: eventos.length,
    areas: {
      supabase: cuenta("[sb]"),
      ficha: cuenta("[ficha]"),
      viajes: cuenta("[viaje]"),
      realtime: cuenta("[rt]"),
      polling: cuenta("[poll]"),
      errores: errores.length,
    },
    ultimoViajeId: ultimoViaje?.datos?.viajeId || null,
    errores: errores.map((e) => e.datos?.mensaje || e.evento),
  };
}

/* ---------- API pública en window ---------- */

export function instalarDiagnostico() {
  const api = {
    log: () =>
      eventos.map((e) => ({
        t: `+${e.ms}ms`,
        area: e.area,
        evento: e.evento,
        ...(e.datos ? { datos: e.datos } : {}),
      })),
    filtro: (area) => eventos.filter((e) => e.area === area),
    crudo: () => eventos,
    resumen,
    copiar: async () => {
      const texto = JSON.stringify({ resumen: resumen(), eventos }, null, 2);
      try {
        await navigator.clipboard.writeText(texto);
        console.log("[diag] copiado al portapapeles");
        return true;
      } catch {
        console.log("[diag] no se pudo copiar; usa diagnostico.descargar()");
        return false;
      }
    },
    descargar: () => {
      const texto = JSON.stringify({ resumen: resumen(), eventos }, null, 2);
      const url = URL.createObjectURL(new Blob([texto], { type: "application/json" }));
      const a = document.createElement("a");
      a.href = url;
      a.download = `diagnostico-${APP}-${Date.now()}.json`;
      a.click();
      setTimeout(() => URL.revokeObjectURL(url), 4000);
    },
    limpiar: () => {
      eventos.length = 0;
      console.log("[diag] registro vaciado");
    },
  };

  window.diagnostico = api;
  window.diag = api;

  console.log(
    "%c trazas del conductor activas ",
    "background:#e70;color:#fff;font-weight:bold;border-radius:3px",
    "\n  diagnostico()                  resumen del estado\n" +
      "  diagnostico.log()              todas las trazas\n" +
      '  diagnostico.filtro("[viaje]")  solo un área\n' +
      "  diagnostico.copiar()           copia el informe\n" +
      "  diagnostico.descargar()        guarda un .json\n" +
      "  diagnostico.limpiar()          vacía el registro"
  );

  return api;
}

