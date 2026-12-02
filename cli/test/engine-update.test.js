import assert from "node:assert/strict";
import fs from "node:fs";
import { mock } from "node:test";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";

import {
  runEngineUpdate,
  updateEngine,
} from "../src/commands/engineUpdate.js";

const HERE = path.dirname(fileURLToPath(import.meta.url));
const LOCAL_ENGINE = path.resolve(HERE, "..", "..", "engine");

function makeTempDir(t) {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), "astra-cli-"));
  t.after(() => fs.rmSync(directory, { recursive: true, force: true }));
  return directory;
}

function makeProject(cwd, name = "mi-juego") {
  const project = path.join(cwd, name);
  fs.mkdirSync(path.join(project, "engine", "core"), { recursive: true });
  fs.mkdirSync(path.join(project, "game", "scenes"), { recursive: true });
  fs.writeFileSync(path.join(project, "engine", "engine.lua"), "-- anterior");
  fs.writeFileSync(path.join(project, "engine", "stale.lua"), "-- viejo");
  fs.writeFileSync(path.join(project, "engine", "core", "events.lua"), "-- viejo");
  fs.writeFileSync(path.join(project, "main.lua"), "-- main del juego");
  fs.writeFileSync(path.join(project, "game", "scenes", "main.lua"), "-- escena");
  return project;
}

function makeRemoteEngine(cwd) {
  const remote = path.join(cwd, "remote-engine");
  fs.mkdirSync(path.join(remote, "core"), { recursive: true });
  fs.mkdirSync(path.join(remote, "lib"), { recursive: true });
  fs.writeFileSync(path.join(remote, "engine.lua"), "-- nuevo");
  fs.writeFileSync(path.join(remote, "core", "events.lua"), "-- nuevo");
  fs.writeFileSync(path.join(remote, "lib", "extra.lua"), "-- extra");
  return remote;
}

function localEngineSource() {
  return async () => ({ path: LOCAL_ENGINE, cleanup() {} });
}

test("updateEngine reemplaza engine/ sin tocar el juego", async (t) => {
  const cwd = makeTempDir(t);
  const project = makeProject(cwd);
  const remote = makeRemoteEngine(cwd);
  const logs = [];

  const result = await updateEngine("mi-juego", {
    cwd,
    log: (message) => logs.push(message),
    engineSource: async () => ({
      path: remote,
      ref: "v9.9.9",
      cleanup() {},
    }),
  });

  assert.equal(result, path.join(project, "engine"));
  assert.equal(
    fs.readFileSync(path.join(project, "engine", "engine.lua"), "utf8"),
    "-- nuevo",
  );
  assert.equal(
    fs.readFileSync(path.join(project, "engine", "core", "events.lua"), "utf8"),
    "-- nuevo",
  );
  assert.ok(fs.existsSync(path.join(project, "engine", "lib", "extra.lua")));
  assert.equal(fs.existsSync(path.join(project, "engine", "stale.lua")), false);
  assert.equal(
    fs.readFileSync(path.join(project, "main.lua"), "utf8"),
    "-- main del juego",
  );
  assert.equal(
    fs.readFileSync(path.join(project, "game", "scenes", "main.lua"), "utf8"),
    "-- escena",
  );
  assert.match(logs.join("\n"), /Engine actualizado en .*v9\.9\.9/);
  assert.deepEqual(
    fs.readdirSync(cwd).filter((name) => name.startsWith(".astra2d-engine-")),
    [],
  );
});

test("updateEngine usa el directorio actual por defecto", async (t) => {
  const cwd = makeTempDir(t);
  makeProject(cwd, ".");
  const remote = makeRemoteEngine(cwd);

  await updateEngine({
    cwd,
    log() {},
    engineSource: async () => ({ path: remote, cleanup() {} }),
  });

  assert.equal(
    fs.readFileSync(path.join(cwd, "engine", "engine.lua"), "utf8"),
    "-- nuevo",
  );
});

test("updateEngine rechaza una ruta que no es un proyecto", async (t) => {
  const cwd = makeTempDir(t);

  await assert.rejects(
    updateEngine(".", {
      cwd,
      log() {},
      engineSource: localEngineSource(),
    }),
    /No se encontró engine\/engine\.lua/,
  );
  assert.deepEqual(fs.readdirSync(cwd), []);
});

test("updateEngine pasa ref al descargador y limpia el temporal", async (t) => {
  const cwd = makeTempDir(t);
  const project = makeProject(cwd);
  const remote = makeRemoteEngine(cwd);
  const seen = [];
  let cleaned = false;

  await updateEngine("mi-juego", {
    cwd,
    log() {},
    engineSource: async (options) => {
      seen.push(options.ref);
      return {
        path: remote,
        ref: options.ref,
        cleanup() {
          cleaned = true;
        },
      };
    },
    ref: "v0.2.0",
  });

  assert.deepEqual(seen, ["v0.2.0"]);
  assert.equal(cleaned, true);
  assert.ok(fs.existsSync(path.join(project, "engine", "engine.lua")));
});

test("updateEngine usa el engine incluido si falla la descarga", async (t) => {
  const cwd = makeTempDir(t);
  const project = makeProject(cwd);
  const logs = [];

  await updateEngine("mi-juego", {
    cwd,
    log: (message) => logs.push(message),
    engineSource: async () => {
      throw new Error("sin red");
    },
  });

  assert.ok(
    fs.statSync(path.join(project, "engine", "engine.lua")).isFile(),
  );
  assert.match(logs.join("\n"), /No se pudo descargar.*sin red/);
  assert.match(logs.join("\n"), /puede no ser la última versión/);
});

test("updateEngine restaura el engine anterior si falla la instalación", async (t) => {
  const cwd = makeTempDir(t);
  const project = makeProject(cwd);
  const remote = makeRemoteEngine(cwd);
  const originalRename = fs.renameSync;
  let calls = 0;

  mock.method(fs, "renameSync", (from, to) => {
    calls += 1;

    if (calls === 2) {
      throw new Error("fallo al instalar");
    }

    return originalRename(from, to);
  });
  t.after(() => mock.restoreAll());

  await assert.rejects(
    updateEngine("mi-juego", {
      cwd,
      log() {},
      engineSource: async () => ({ path: remote, cleanup() {} }),
    }),
    /fallo al instalar/,
  );

  assert.equal(
    fs.readFileSync(path.join(project, "engine", "engine.lua"), "utf8"),
    "-- anterior",
  );
  assert.ok(fs.existsSync(path.join(project, "engine", "stale.lua")));
});

test("runEngineUpdate acepta --ref y muestra la ayuda", async (t) => {
  const cwd = makeTempDir(t);
  makeProject(cwd);
  const remote = makeRemoteEngine(cwd);
  const seen = [];
  const logs = [];

  await runEngineUpdate(["--ref=v1.2.3", "mi-juego"], {
    cwd,
    log: (message) => logs.push(message),
    engineSource: async (options) => {
      seen.push(options.ref);
      return { path: remote, ref: options.ref, cleanup() {} };
    },
  });

  assert.deepEqual(seen, ["v1.2.3"]);

  const help = await runEngineUpdate(["--help"], { cwd, log() {} });
  assert.equal(help, null);
  await assert.rejects(
    runEngineUpdate(["--ref"], { cwd, log() {} }),
    /Falta el valor para --ref/,
  );
});
