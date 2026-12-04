#!/usr/bin/env node
/**
 * vello-motion v1.0 React/TSX -> Scene IR / Film IR JSON Bridge
 *
 * Compiles declarative Remotion-style JSX/TSX or ESM single-scene (`<Scene>`)
 * or multi-scene (`<Film>` + `<SceneSlide>`) definitions into a deterministic
 * JSON IR consumed directly by the native Rust GPU engine (`vello-motion`)
 * with zero Chromium / zero Node runtime required at render time.
 *
 * Usage:
 *   node bridge/tsx_to_ir.mjs \
 *     --in examples/ch1_v1_multiscene.jsx \
 *     --out examples/ch1_v1_multiscene.json \
 *     [--timeline path/to/timeline.json] \
 *     [--compact]
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import {
  setActiveTimeline,
  wordFrame,
  wordFrameAfter,
  wordSec,
} from "./dsl.mjs";

function parseArgs(argv) {
  const args = {
    inFile: null,
    outFile: null,
    timelineFile: null,
    pretty: true,
  };
  for (let i = 2; i < argv.length; i++) {
    const a = argv[i];
    if (a === "--in" || a === "-i") {
      args.inFile = argv[++i];
    } else if (a === "--out" || a === "-o") {
      args.outFile = argv[++i];
    } else if (a === "--timeline" || a === "-t") {
      args.timelineFile = argv[++i];
    } else if (a === "--compact") {
      args.pretty = false;
    } else if (a === "--help" || a === "-h") {
      console.log(
        "Usage: node bridge/tsx_to_ir.mjs --in <scene.jsx|tsx|mjs> --out <ir.json> [--timeline <timeline.json>] [--compact]"
      );
      process.exit(0);
    }
  }
  if (!args.inFile || !args.outFile) {
    console.error("Error: --in <file> and --out <file> are required.");
    process.exit(1);
  }
  return args;
}

/**
 * Recursive-descent JSX -> `h(Tag, props, ...children)` transpiler.
 * Supports PascalCase components (`<Film>`, `<SceneSlide>`, `<FlexBox>`, `<RichText>`,
 * `<Span>`, `<StampSlam>`, `<BitMatrix>`, `<LogPlot>`, `<Diagram>`, `<Connector>`, ...),
 * fragments (`<>...</>`), string/expression/boolean/spread attributes, nested `{expr}`
 * with nested JSX, and JSX comments `{/* ... *\/}`. Zero external npm dependencies.
 */
export function transpileJsx(source) {
  const n = source.length;
  let i = 0;

  function isIdentStart(ch) {
    return (ch >= "A" && ch <= "Z") || (ch >= "a" && ch <= "z") || ch === "_" || ch === "$";
  }
  function isIdentChar(ch) {
    return isIdentStart(ch) || (ch >= "0" && ch <= "9");
  }
  function isSpace(ch) {
    return ch === " " || ch === "\t" || ch === "\n" || ch === "\r";
  }

  function skipWs() {
    while (i < n && isSpace(source[i])) i++;
  }

  function readString(quote) {
    const start = i;
    i++; // opening quote
    while (i < n) {
      const ch = source[i];
      if (ch === "\\") {
        i += 2;
      } else if (ch === quote) {
        i++;
        break;
      } else {
        i++;
      }
    }
    return source.slice(start, i);
  }

  function readTemplateLiteral() {
    let out = "`";
    i++; // opening `
    while (i < n) {
      const ch = source[i];
      if (ch === "\\") {
        out += source.slice(i, i + 2);
        i += 2;
      } else if (ch === "`") {
        out += "`";
        i++;
        break;
      } else if (ch === "$" && source[i + 1] === "{") {
        out += "${";
        i += 2;
        out += transpileJsUntil("}");
        out += "}";
      } else {
        out += ch;
        i++;
      }
    }
    return out;
  }

  function looksLikeJsxStart() {
    if (source[i] !== "<") return false;
    const next = source[i + 1];
    if (next === ">") return true; // Fragment <>
    // Match PascalCase component tags (<Film, <Scene, <FlexBox, <RichText, etc.)
    if (next >= "A" && next <= "Z") {
      let j = i + 2;
      while (j < n && (isIdentChar(source[j]) || source[j] === ".")) j++;
      const after = source[j];
      if (isSpace(after) || after === ">" || after === "/") {
        return true;
      }
    }
    return false;
  }

  function prevNonWsTokenAllowsJsx(outSoFar) {
    const trimmed = outSoFar.trimEnd();
    if (trimmed.length === 0) return true;
    const last = trimmed[trimmed.length - 1];
    if ("([,=:?{;!&|".includes(last)) return true;
    if (trimmed.endsWith("=>") || trimmed.endsWith("return")) return true;
    return false;
  }

  function parseJsxElement() {
    i++; // consume '<'
    let tagName = "";
    let isFragment = false;

    if (source[i] === ">") {
      isFragment = true;
      tagName = "Fragment";
      i++; // consume '>'
    } else {
      const tagStart = i;
      while (i < n && (isIdentChar(source[i]) || source[i] === ".")) i++;
      tagName = source.slice(tagStart, i);
    }

    const propEntries = [];
    let selfClosing = false;

    if (!isFragment) {
      while (i < n) {
        skipWs();
        if (source[i] === "/" && source[i + 1] === ">") {
          selfClosing = true;
          i += 2;
          break;
        }
        if (source[i] === ">") {
          i++;
          break;
        }
        if (source[i] === "{") {
          // Spread prop {...obj}
          i++;
          const expr = transpileJsUntil("}").trim();
          propEntries.push(expr);
          continue;
        }
        const attrStart = i;
        while (i < n && (isIdentChar(source[i]) || source[i] === "-")) i++;
        const attrName = source.slice(attrStart, i);
        if (!attrName) {
          throw new Error(`Unexpected character in JSX opening tag <${tagName}> at offset ${i}`);
        }
        skipWs();
        const keyExpr = attrName.includes("-") ? JSON.stringify(attrName) : attrName;
        if (source[i] === "=") {
          i++;
          skipWs();
          if (source[i] === '"' || source[i] === "'") {
            const val = readString(source[i]);
            propEntries.push(`${keyExpr}: ${val}`);
          } else if (source[i] === "{") {
            i++;
            const expr = transpileJsUntil("}").trim();
            propEntries.push(`${keyExpr}: (${expr})`);
          } else {
            throw new Error(`Expected string or {expr} for JSX attr '${attrName}' at offset ${i}`);
          }
        } else {
          propEntries.push(`${keyExpr}: true`);
        }
      }
    }

    const propsCode = propEntries.length > 0 ? `{ ${propEntries.join(", ")} }` : "null";
    if (selfClosing) {
      return `h(${tagName}, ${propsCode})`;
    }

    // Parse children until closing tag
    const children = [];
    while (i < n) {
      if (source[i] === "<" && source[i + 1] === "/") {
        i += 2;
        if (isFragment) {
          skipWs();
          if (source[i] !== ">") {
            throw new Error(`Expected closing fragment '</>' at offset ${i}`);
          }
          i++;
        } else {
          const closeStart = i;
          while (i < n && (isIdentChar(source[i]) || source[i] === ".")) i++;
          const closeName = source.slice(closeStart, i);
          skipWs();
          if (source[i] !== ">") {
            throw new Error(`Expected '>' after closing tag </${closeName}> at offset ${i}`);
          }
          i++;
          if (closeName !== tagName) {
            throw new Error(`Mismatched JSX closing tag: expected </${tagName}>, got </${closeName}>`);
          }
        }
        break;
      }

      if (source[i] === "<") {
        children.push(parseJsxElement());
      } else if (source[i] === "{") {
        i++;
        const expr = transpileJsUntil("}").trim();
        // Skip empty / comment-only `{/* ... */}` blocks
        const stripped = expr.replace(/\/\*[\s\S]*?\*\//g, "").trim();
        if (stripped.length > 0) {
          children.push(`(${expr})`);
        }
      } else {
        const textStart = i;
        while (i < n && source[i] !== "<" && source[i] !== "{") i++;
        const rawText = source.slice(textStart, i);
        const normalized = normalizeJsxText(rawText);
        if (normalized.length > 0) {
          children.push(JSON.stringify(normalized));
        }
      }
    }

    if (children.length === 0) {
      return `h(${tagName}, ${propsCode})`;
    }
    return `h(${tagName}, ${propsCode}, ${children.join(", ")})`;
  }

  function normalizeJsxText(raw) {
    if (!raw.includes("\n") && !raw.includes("\r")) {
      return raw;
    }
    const lines = raw.split(/\r?\n/);
    const cleaned = [];
    for (let idx = 0; idx < lines.length; idx++) {
      let line = lines[idx];
      if (idx > 0) line = line.trimStart();
      if (idx < lines.length - 1) line = line.trimEnd();
      if (line.length > 0) cleaned.push(line);
    }
    return cleaned.join(" ");
  }

  function transpileJsUntil(stopChar) {
    let out = "";
    let braceDepth = 0;

    while (i < n) {
      const ch = source[i];

      if (stopChar && ch === stopChar && braceDepth === 0) {
        i++; // consume stopChar
        return out;
      }

      // Line comment
      if (ch === "/" && source[i + 1] === "/") {
        const start = i;
        while (i < n && source[i] !== "\n") i++;
        out += source.slice(start, i);
        continue;
      }

      // Block comment
      if (ch === "/" && source[i + 1] === "*") {
        const start = i;
        i += 2;
        while (i < n && !(source[i] === "*" && source[i + 1] === "/")) i++;
        i += 2;
        out += source.slice(start, i);
        continue;
      }

      // Strings
      if (ch === '"' || ch === "'") {
        out += readString(ch);
        continue;
      }
      if (ch === "`") {
        out += readTemplateLiteral();
        continue;
      }

      if (ch === "{") {
        braceDepth++;
        out += ch;
        i++;
        continue;
      }
      if (ch === "}") {
        braceDepth--;
        out += ch;
        i++;
        continue;
      }

      if (ch === "<" && looksLikeJsxStart() && prevNonWsTokenAllowsJsx(out)) {
        out += parseJsxElement();
        continue;
      }

      out += ch;
      i++;
    }

    return out;
  }

  return transpileJsUntil(null);
}

/**
 * Rewrite relative ESM import specifiers so a transpiled module can be loaded
 * directly via a `data:text/javascript` URL without leaving scratch files on disk.
 */
function rewriteRelativeImports(code, sourceDir) {
  return code.replace(
    /(from\s+)(["'])(\.\.?\/[^"']+)\2/g,
    (_m, prefix, quote, relPath) => {
      const absUrl = pathToFileURL(path.resolve(sourceDir, relPath)).href;
      return `${prefix}${quote}${absUrl}${quote}`;
    }
  );
}

function countNodes(nodes) {
  let count = 0;
  for (const n of nodes) {
    count += 1;
    if (Array.isArray(n.children)) {
      count += countNodes(n.children);
    }
  }
  return count;
}

/**
 * Mirror `src/timeline.rs::CompiledFilmTimeline::compile` frame span calculation
 * for build-time verification and summary reporting.
 */
function compileFilmSpans(film) {
  const spans = [];
  let totalFrames = 0;
  for (let idx = 0; idx < film.scenes.length; idx++) {
    const entry = film.scenes[idx];
    const dur = entry.scene?.canvas?.duration_frames ?? 0;
    if (dur <= 0) {
      throw new Error(`Film scene '${entry.id}' (index ${idx}) must have duration_frames > 0`);
    }
    let startFrame = 0;
    let effOverlap = 0;
    if (spans.length > 0) {
      const prev = spans[spans.length - 1];
      const prevAvail = Math.max(0, prev.durationFrames - prev.overlapPrevFrames);
      effOverlap = Math.min(entry.overlap_prev_frames ?? 0, prevAvail, dur);
      startFrame = Math.max(0, prev.endFrame - effOverlap);
    }
    const endFrame = startFrame + dur;
    totalFrames = Math.max(totalFrames, endFrame);
    spans.push({
      id: entry.id,
      startFrame,
      endFrame,
      durationFrames: dur,
      overlapPrevFrames: effOverlap,
      transition: entry.transition ?? "cut",
      backdrops: (entry.scene.backdrops ?? []).length,
      nodes: countNodes(entry.scene.nodes ?? []),
    });
  }
  return { totalFrames, spans };
}

function isSceneIr(obj) {
  return Boolean(obj && obj.canvas && Array.isArray(obj.nodes));
}

function isFilmIr(obj) {
  return Boolean(
    obj &&
      Array.isArray(obj.scenes) &&
      typeof obj.width === "number" &&
      typeof obj.height === "number" &&
      typeof obj.fps === "number"
  );
}

async function main() {
  const args = parseArgs(process.argv);
  const absIn = path.resolve(args.inFile);
  const absOut = path.resolve(args.outFile);

  if (!fs.existsSync(absIn)) {
    console.error(`Input scene file not found: ${absIn}`);
    process.exit(1);
  }

  let timeline = null;
  const scenesById = new Map();
  if (args.timelineFile) {
    const absTimeline = path.resolve(args.timelineFile);
    if (!fs.existsSync(absTimeline)) {
      console.error(`Timeline JSON file not found: ${absTimeline}`);
      process.exit(1);
    }
    timeline = JSON.parse(fs.readFileSync(absTimeline, "utf8"));
    setActiveTimeline(timeline);
    if (Array.isArray(timeline.scenes)) {
      for (const s of timeline.scenes) {
        if (s && s.id) scenesById.set(s.id, s);
      }
    }
  } else {
    setActiveTimeline(null);
  }

  const compileCtx = {
    timeline,
    scenesById,
    getScene: (id) => scenesById.get(id) ?? null,
    wordFrame,
    wordFrameAfter,
    wordSec,
  };

  const ext = path.extname(absIn).toLowerCase();
  let mod;

  if (ext === ".jsx" || ext === ".tsx") {
    const raw = fs.readFileSync(absIn, "utf8");
    const js = rewriteRelativeImports(transpileJsx(raw), path.dirname(absIn));
    const dataUrl = `data:text/javascript;base64,${Buffer.from(js, "utf8").toString("base64")}`;
    mod = await import(dataUrl);
  } else {
    mod = await import(pathToFileURL(absIn).href);
  }

  const exported = mod.default ?? mod.film ?? mod.scene ?? mod.buildFilm ?? mod.buildScene;
  const ir = typeof exported === "function" ? await exported(compileCtx) : exported;

  if (!isSceneIr(ir) && !isFilmIr(ir)) {
    throw new Error(
      `Scene module ${absIn} must export a <Scene> or <Film> IR object (or builder function returning one).`
    );
  }

  if (isFilmIr(ir)) {
    for (let idx = 0; idx < ir.scenes.length; idx++) {
      const entry = ir.scenes[idx];
      if (!entry || !entry.id || !isSceneIr(entry.scene)) {
        throw new Error(
          `FilmIr scene at index ${idx} in ${absIn} must have an 'id' and valid 'scene' IR.`
        );
      }
    }
  }

  fs.mkdirSync(path.dirname(absOut), { recursive: true });
  const json = args.pretty ? JSON.stringify(ir, null, 2) + "\n" : JSON.stringify(ir);
  fs.writeFileSync(absOut, json, "utf8");

  if (isFilmIr(ir)) {
    const { totalFrames, spans } = compileFilmSpans(ir);
    const totalSec = (totalFrames / Math.max(1, ir.fps)).toFixed(2);
    console.log("vello-motion TSX -> Film IR compiled cleanly");
    console.log(`  source:    ${absIn}`);
    if (args.timelineFile) {
      console.log(`  timeline:  ${path.resolve(args.timelineFile)} (${scenesById.size} scenes)`);
    }
    console.log(`  output:    ${absOut}`);
    console.log(
      `  film:      ${ir.width}x${ir.height} @ ${ir.fps}fps (${totalFrames} compiled frames / ${totalSec}s across ${spans.length} scenes)`
    );
    for (const s of spans) {
      const ov = s.overlapPrevFrames > 0 ? ` [${s.transition} ${s.overlapPrevFrames}f]` : "";
      console.log(
        `    - ${s.id}: frames [${s.startFrame}..${s.endFrame}) (${s.durationFrames}f)${ov} — ${s.backdrops} backdrops, ${s.nodes} nodes`
      );
    }
  } else {
    console.log("vello-motion TSX -> Scene IR compiled cleanly");
    console.log(`  source:    ${absIn}`);
    if (args.timelineFile) {
      console.log(`  timeline:  ${path.resolve(args.timelineFile)} (${scenesById.size} scenes)`);
    }
    console.log(`  output:    ${absOut}`);
    console.log(
      `  canvas:    ${ir.canvas.width}x${ir.canvas.height} @ ${ir.canvas.fps}fps (${ir.canvas.duration_frames} frames)`
    );
    console.log(
      `  structure: ${(ir.backdrops ?? []).length} backdrops, ${countNodes(ir.nodes)} nodes`
    );
  }
}

const isCliEntry =
  process.argv[1] &&
  path.resolve(process.argv[1]) === path.resolve(fileURLToPath(import.meta.url));

if (isCliEntry) {
  main().catch((err) => {
    console.error("TSX -> IR bridge failed:", err);
    process.exit(1);
  });
}
