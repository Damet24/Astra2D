import fs from "node:fs";
import path from "node:path";

import { CliError } from "../errors.js";
import {
  downloadEngine,
  findLocalEngineSource,
} from "../services/engineSource.js";

export const ENGINE_UPDATE_USAGE =
  "Uso: astra2d engine:update [ruta] [--ref <tag>]  (alias: e:u)";

export const ENGINE_UPDATE_HELP = `${ENGINE_UPDATE_USAGE}

Reemplaza engine/ en un proyecto Astra2D existente por el engine del último
release/tag de GitHub, o del tag indicado con --ref. No toca main.lua ni game/.

Argumentos:
  ruta           Raíz del proyecto; por defecto ".".

Opciones:
  --ref <tag>    Usa un release/tag concreto en lugar del último.
  -h, --help     Muestra esta ayuda.

Ejemplos:
  astra2d engine:update
  astra2d engine:update ../mi-juego
  astra2d e:u . --ref v0.3.0

Si falla la descarga, avisa y usa el engine incluido en el paquete. Si algo falla
durante el reemplazo, se restaura el engine anterior.`;

function parseArgs(args) {
  const positional = [];
  let ref;

  for (let i = 0; i < args.length; i += 1) {
    const arg = args[i];

    if (arg === "--help" || arg === "-h") {
      return { help: true };
    }

    if (arg === "--ref" || arg.startsWith("--ref=")) {
      const value = arg === "--ref" ? args[++i] : arg.slice("--ref=".length);

      if (!value) {
        throw new CliError(`Falta el valor para --ref. ${ENGINE_UPDATE_USAGE}`);
      }

      ref = value;
      continue;
    }

    if (arg.startsWith("-")) {
      throw new CliError(`Opción desconocida: ${arg}`);
    }

    positional.push(arg);
  }

  if (positional.length > 1) {
    throw new CliError(`Demasiados argumentos. ${ENGINE_UPDATE_USAGE}`);
  }

  return { basePath: positional[0] ?? ".", ref };
}

function resolveEngineTarget(cwd, basePath) {
  const target = path.resolve(cwd, basePath);

  if (!fs.existsSync(target) || !fs.statSync(target).isDirectory()) {
    throw new CliError(`La ruta no es un directorio: ${target}`);
  }

  const engineTarget = path.join(target, "engine");
  const hasEngine =
    fs.existsSync(engineTarget) &&
    fs.statSync(engineTarget).isDirectory() &&
    fs.existsSync(path.join(engineTarget, "engine.lua"));

  if (!hasEngine) {
    throw new CliError(
      `No se encontró engine/engine.lua en ${target}. ` +
        "Este comando actualiza proyectos Astra2D existentes; usa init para crear uno.",
    );
  }

  return engineTarget;
}

function replaceEngine(source, engineTarget) {
  // Preparamos el engine nuevo junto al destino para que los rename sean atómicos
  // dentro del mismo filesystem.
  const stagingRoot = fs.mkdtempSync(
    path.join(path.dirname(engineTarget), ".astra2d-engine-"),
  );
  const stagedEngine = path.join(stagingRoot, "engine");
  const backup = path.join(stagingRoot, "backup");
  let oldMoved = false;
  let installed = false;
  let keepBackup = false;

  try {
    fs.cpSync(source, stagedEngine, { recursive: true, errorOnExist: true });

    if (!fs.existsSync(path.join(stagedEngine, "engine.lua"))) {
      throw new CliError("El engine de origen no contiene engine.lua");
    }

    fs.renameSync(engineTarget, backup);
    oldMoved = true;
    fs.renameSync(stagedEngine, engineTarget);
    installed = true;
  } catch (error) {
    if (oldMoved && !installed && fs.existsSync(backup)) {
      if (fs.existsSync(engineTarget)) {
        keepBackup = true;
        throw new CliError(
          `${error.message}. El engine anterior quedó en ${backup}`,
        );
      }

      try {
        fs.renameSync(backup, engineTarget);
      } catch (restoreError) {
        keepBackup = true;
        throw new CliError(
          `${error.message}. No se pudo restaurar engine/ ` +
            `(${restoreError.message}); el engine anterior quedó en ${backup}`,
        );
      }
    }

    throw error;
  } finally {
    if (!keepBackup) {
      fs.rmSync(stagingRoot, { recursive: true, force: true });
    }
  }
}

export async function updateEngine(targetPath, options = {}) {
  if (targetPath && typeof targetPath === "object") {
    options = targetPath;
    targetPath = undefined;
  }

  const cwd = options.cwd || process.cwd();
  const log = options.log || (() => {});
  const engineTarget = resolveEngineTarget(cwd, targetPath ?? ".");

  let engine;
  let usedFallback = false;
  const fetchEngine = options.engineSource || downloadEngine;

  try {
    engine = await fetchEngine({ log, ref: options.ref });
  } catch (error) {
    usedFallback = true;
    log(
      `No se pudo descargar el engine desde GitHub (${error.message}). ` +
        "Usando la copia incluida en el paquete.",
    );

    const localEngine = findLocalEngineSource();

    if (!localEngine) {
      throw new CliError(
        "No se encontró una copia local de engine/ para usar como fallback",
      );
    }

    engine = { path: localEngine, cleanup() {} };
  }

  try {
    replaceEngine(engine.path, engineTarget);
  } finally {
    engine.cleanup?.();
  }

  const ref = engine.ref ? ` (${engine.ref})` : "";
  log(`Engine actualizado en ${engineTarget}${ref}`);

  if (usedFallback) {
    log(
      "Aviso: se instaló la copia incluida en la CLI, que puede no ser la última versión.",
    );
  }

  return engineTarget;
}

export async function runEngineUpdate(args, options = {}) {
  const parsed = parseArgs(args);

  if (parsed.help) {
    const log = options.log || (() => {});
    log(ENGINE_UPDATE_HELP);
    return null;
  }

  return updateEngine(parsed.basePath, {
    ...options,
    ref: options.ref ?? parsed.ref,
  });
}
