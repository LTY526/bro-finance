#!/usr/bin/env node
import { execFileSync } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT_DIR = path.resolve(__dirname, '..');

const IGNORED_DIRS = new Set([
  '.git',
  '.build',
  '.audit',
  'DerivedData',
  'node_modules',
  'bro-finance.xcodeproj',
  'scratch',
]);

const VENDORED_SWIFT_PREFIXES = [
  'src/App/Shared/BroDesign/',
  'src/App/Shared/SweetUI/',
];

const FX_NETWORK_ALLOWLIST = new Set([
  'src/Infrastructure/FX/FXRateSyncService.swift',
  'src/App/Shared/FXSyncSettings.swift',
]);

const UI_IMPORT_PATTERN =
  /^\s*(?:@(?:testable|preconcurrency)\s+)*(?:(?:public|internal|package|fileprivate|private)\s+)?import\s+(?:(?:typealias|struct|class|enum|protocol|let|var|func)\s+)?(SwiftUI|UIKit|AppIntents|WidgetKit|Charts)\b/;

const PAID_SWIFT_PATTERN =
  /\b(?:import\s+CloudKit|CKContainer|NSUbiquitousKeyValueStore|ubiquityIdentityToken|url\(forUbiquityContainerIdentifier|registerForRemoteNotifications)\b/;

const PAID_ENTITLEMENT_PATTERN =
  /\b(?:aps-environment|com\.apple\.developer\.icloud-container-identifiers|com\.apple\.developer\.icloud-services|com\.apple\.developer\.ubiquity-kvstore-identifier|com\.apple\.developer\.applesignin)\b/;

const NETWORK_API_PATTERN = /\b(?:URLSession|URLSessionConfiguration|URLRequest)\b/;
const SHARED_SESSION_PATTERN = /\bURLSession\.shared\b/;

const TEST_SKIP_PATTERN = /\bXCTSkip\s*\(|\.disabled\s*\(/;
const TRACKED_SKIP_COMMENT_PATTERN = /\/\/\s*tracked-skip:\s*\S/;
const TEST_DOUBLE_TYPE_PATTERN =
  /\b(?:class|struct|actor|enum)\s+((?:Mock|Stub|Fake)[A-Za-z0-9_]*)\b/;
const URL_PROTOCOL_SUBCLASS_PATTERN =
  /\b(?:class|struct|actor)\s+([A-Za-z0-9_]+)\s*:[^{]*\bURLProtocol\b/;

// Frozen leaf HTTP stub allowlist: any new Mock*/Stub*/Fake* or URLProtocol type
// must live in tests/Helpers/.
const LEGACY_TEST_DOUBLE_ALLOWLIST = new Map([
  ['tests/InfrastructureTests/FXRateSyncServiceTests.swift', new Set(['MockFXURLProtocol'])],
]);

/**
 * Strips Swift line comments, nested block comments, and string literal interiors
 * while preserving exact line count so reported line numbers stay accurate.
 */
function stripSwiftCommentsAndStrings(source, { stripStrings = true } = {}) {
  let out = '';
  let i = 0;
  const len = source.length;
  let blockDepth = 0;

  while (i < len) {
    const ch = source[i];
    const next = source[i + 1];

    if (blockDepth > 0) {
      if (ch === '/' && next === '*') {
        blockDepth++;
        out += '  ';
        i += 2;
      } else if (ch === '*' && next === '/') {
        blockDepth--;
        out += '  ';
        i += 2;
      } else {
        out += ch === '\n' ? '\n' : ' ';
        i++;
      }
      continue;
    }

    if (ch === '/' && next === '/') {
      out += '  ';
      i += 2;
      while (i < len && source[i] !== '\n') {
        out += ' ';
        i++;
      }
      continue;
    }

    if (ch === '/' && next === '*') {
      blockDepth = 1;
      out += '  ';
      i += 2;
      continue;
    }

    // Raw string literals: #"..."# or #"""..."""#
    if (ch === '#') {
      let hashes = 0;
      while (i + hashes < len && source[i + hashes] === '#') hashes++;
      if (source[i + hashes] === '"') {
        const isMultiline =
          source[i + hashes + 1] === '"' && source[i + hashes + 2] === '"';
        const quoteLen = isMultiline ? 3 : 1;
        out += '#'.repeat(hashes) + '"'.repeat(quoteLen);
        i += hashes + quoteLen;
        const closeDelim = '"'.repeat(quoteLen) + '#'.repeat(hashes);
        while (i < len) {
          if (source.startsWith(closeDelim, i)) {
            out += closeDelim;
            i += closeDelim.length;
            break;
          }
          out += !stripStrings || source[i] === '\n' ? source[i] : ' ';
          i++;
        }
        continue;
      }
    }

    // Multi-line string literal """..."""
    if (ch === '"' && next === '"' && source[i + 2] === '"') {
      out += '"""';
      i += 3;
      while (i < len) {
        if (source[i] === '"' && source[i + 1] === '"' && source[i + 2] === '"') {
          out += '"""';
          i += 3;
          break;
        }
        out += !stripStrings || source[i] === '\n' ? source[i] : ' ';
        i++;
      }
      continue;
    }

    // Single-line string literal "..."
    if (ch === '"') {
      out += '"';
      i++;
      while (i < len) {
        if (source[i] === '\\' && i + 1 < len) {
          if (!stripStrings) {
            out += source[i] + source[i + 1];
          } else {
            out += source[i + 1] === '\n' ? ' \n' : '  ';
          }
          i += 2;
          continue;
        }
        if (source[i] === '"') {
          out += '"';
          i++;
          break;
        }
        out += !stripStrings || source[i] === '\n' ? source[i] : ' ';
        i++;
      }
      continue;
    }

    out += ch;
    i++;
  }

  return out;
}

function stripYamlComments(source) {
  return source
    .split('\n')
    .map((line) => {
      let inSingle = false;
      let inDouble = false;
      for (let i = 0; i < line.length; i++) {
        const ch = line[i];
        if (ch === "'" && !inDouble) inSingle = !inSingle;
        else if (ch === '"' && !inSingle && line[i - 1] !== '\\') inDouble = !inDouble;
        else if (ch === '#' && !inSingle && !inDouble) return line.slice(0, i);
      }
      return line;
    })
    .join('\n');
}

function sha256(buf) {
  return crypto.createHash('sha256').update(buf).digest('hex');
}

function walkFiles(dir, predicate, results = []) {
  if (!fs.existsSync(dir)) return results;
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    if (IGNORED_DIRS.has(entry.name)) continue;
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      walkFiles(full, predicate, results);
    } else if (entry.isFile()) {
      const rel = path.relative(ROOT_DIR, full).split(path.sep).join('/');
      if (predicate(rel, full)) results.push({ rel, full });
    }
  }
  return results;
}

function isVendoredSwift(rel) {
  return VENDORED_SWIFT_PREFIXES.some((prefix) => rel.startsWith(prefix));
}

function findPatternHits(text, pattern) {
  const hits = [];
  const lines = text.split('\n');
  lines.forEach((line, idx) => {
    if (pattern.test(line)) {
      hits.push({ line: idx + 1, text: line.trim() });
    }
  });
  return hits;
}

// --- Rule evaluators (pure functions used by both live scan and --self-test) ---

function verifyLockfileEntries(entries, readFileBuffer) {
  const violations = [];
  for (const [relPath, expectedHash] of Object.entries(entries)) {
    const buf = readFileBuffer(relPath);
    if (buf === null) {
      violations.push({
        rule: 'SC-01',
        file: relPath,
        line: 1,
        message: 'Vendored BroDesign file listed in bro-design.lock.json is missing.',
      });
      continue;
    }
    const actualHash = sha256(buf);
    if (actualHash !== expectedHash) {
      violations.push({
        rule: 'SC-01',
        file: relPath,
        line: 1,
        message: `Vendored BroDesign file modified outside sync (expected ${expectedHash.slice(0, 12)}, got ${actualHash.slice(0, 12)}). Re-sync via bro-design/scripts/sync.mjs.`,
      });
    }
  }
  return violations;
}

function checkSC02(relPath, source) {
  if (!relPath.startsWith('src/Domain/') && !relPath.startsWith('src/Application/')) {
    return [];
  }
  const cleaned = stripSwiftCommentsAndStrings(source);
  return findPatternHits(cleaned, UI_IMPORT_PATTERN).map((hit) => ({
    rule: 'SC-02',
    file: relPath,
    line: hit.line,
    message: `UI framework import is forbidden in Domain/Application: ${hit.text}`,
  }));
}

function checkSC03Swift(relPath, source) {
  if (!relPath.startsWith('src/') || isVendoredSwift(relPath)) return [];
  const cleaned = stripSwiftCommentsAndStrings(source);
  return findPatternHits(cleaned, PAID_SWIFT_PATTERN).map((hit) => ({
    rule: 'SC-03',
    file: relPath,
    line: hit.line,
    message: `Paid Apple Developer cloud/push API is forbidden: ${hit.text}`,
  }));
}

function checkSC03Config(relPath, source) {
  const cleaned = relPath.endsWith('.yml') || relPath.endsWith('.yaml')
    ? stripYamlComments(source)
    : source;
  return findPatternHits(cleaned, PAID_ENTITLEMENT_PATTERN).map((hit) => ({
    rule: 'SC-03',
    file: relPath,
    line: hit.line,
    message: `Paid Apple Developer entitlement is forbidden: ${hit.text}`,
  }));
}

function checkSC04(relPath, source) {
  if (!relPath.startsWith('src/') || isVendoredSwift(relPath)) return [];
  const cleaned = stripSwiftCommentsAndStrings(source);
  const violations = [];

  for (const hit of findPatternHits(cleaned, SHARED_SESSION_PATTERN)) {
    violations.push({
      rule: 'SC-04',
      file: relPath,
      line: hit.line,
      message: `URLSession.shared is forbidden (use ephemeral no-cookie session in FXRateSyncService): ${hit.text}`,
    });
  }

  if (!FX_NETWORK_ALLOWLIST.has(relPath)) {
    for (const hit of findPatternHits(cleaned, NETWORK_API_PATTERN)) {
      if (SHARED_SESSION_PATTERN.test(hit.text)) continue; // already reported above
      violations.push({
        rule: 'SC-04',
        file: relPath,
        line: hit.line,
        message: `Outbound networking APIs are restricted to FXRateSyncService: ${hit.text}`,
      });
    }
  }
  return violations;
}

function checkSC05TestSkips(relPath, source) {
  if (!relPath.startsWith('tests/')) return [];
  const rawLines = source.split('\n');
  const cleanedLines = stripSwiftCommentsAndStrings(source, { stripStrings: false }).split('\n');
  const violations = [];

  cleanedLines.forEach((line, idx) => {
    if (!TEST_SKIP_PATTERN.test(line)) return;
    const prevRaw = idx > 0 ? rawLines[idx - 1] : '';
    const currRaw = rawLines[idx];
    if (
      TRACKED_SKIP_COMMENT_PATTERN.test(currRaw) ||
      TRACKED_SKIP_COMMENT_PATTERN.test(prevRaw)
    ) {
      return;
    }
    violations.push({
      rule: 'SC-05',
      file: relPath,
      line: idx + 1,
      message: `Skipped or disabled test without "// tracked-skip: <reason>" justification: ${line.trim()}`,
    });
  });

  return violations;
}

function checkSC06TestDoubles(relPath, source) {
  if (!relPath.startsWith('tests/') || relPath.startsWith('tests/Helpers/')) {
    return [];
  }
  const grandfathered = LEGACY_TEST_DOUBLE_ALLOWLIST.get(relPath);
  const cleaned = stripSwiftCommentsAndStrings(source, { stripStrings: true });
  const lines = cleaned.split('\n');
  const violations = [];

  lines.forEach((line, idx) => {
    const doubleMatch = line.match(TEST_DOUBLE_TYPE_PATTERN);
    if (doubleMatch) {
      const typeName = doubleMatch[1];
      if (!grandfathered?.has(typeName)) {
        violations.push({
          rule: 'SC-06',
          file: relPath,
          line: idx + 1,
          message: `New Mock/Stub/Fake test double "${typeName}" outside tests/Helpers/ is forbidden. Exercise real domain/application/infrastructure stores instead.`,
        });
      }
      return;
    }
    const protoMatch = line.match(URL_PROTOCOL_SUBCLASS_PATTERN);
    if (protoMatch) {
      const typeName = protoMatch[1];
      if (!grandfathered?.has(typeName)) {
        violations.push({
          rule: 'SC-06',
          file: relPath,
          line: idx + 1,
          message: `New URLProtocol test double "${typeName}" outside tests/Helpers/ is forbidden.`,
        });
      }
    }
  });

  return violations;
}

const TAB_BAR_MINIMIZE_ON_SCROLL_PATTERN = /\.tabBarMinimizeBehavior\s*\(\s*\.onScrollDown\s*\)/;

function checkSC07TabBarMinimize(relPath, source) {
  if (!relPath.startsWith('src/')) return [];
  const cleaned = stripSwiftCommentsAndStrings(source, { stripStrings: true });
  const lines = cleaned.split('\n');
  const violations = [];
  lines.forEach((line, idx) => {
    if (TAB_BAR_MINIMIZE_ON_SCROLL_PATTERN.test(line)) {
      violations.push({
        rule: 'SC-07',
        file: relPath,
        line: idx + 1,
        message: 'Do not enable .tabBarMinimizeBehavior(.onScrollDown) on FAB-bearing TabView shells (iOS 26 exposes no public collapse animation progress, causing hardware FAB lag/desync).',
      });
    }
  });
  return violations;
}

function findBroDesignAuditScript() {
  const candidates = [
    process.env.BRO_DESIGN_DIR,
    path.resolve(ROOT_DIR, '../bro-design'),
    '/Users/user/Documents/bro-design',
  ].filter(Boolean);

  for (const dir of candidates) {
    const script = path.join(dir, 'scripts/audit-drift.mjs');
    if (fs.existsSync(script)) return script;
  }
  return null;
}

// --- Self-test suite ---

function runSelfTest() {
  const failures = [];
  const assert = (ruleId, label, condition) => {
    if (!condition) failures.push(`[${ruleId}] ${label}`);
  };

  // SC-01: lockfile SHA-256 verification
  const goodBuf = Buffer.from('public enum BroColor {}\n');
  const goodHash = sha256(goodBuf);
  const sc01Bad = verifyLockfileEntries(
    { 'src/App/Shared/BroDesign/BroTokens.swift': goodHash },
    () => Buffer.from('public enum BroColor { /* hand-edited */ }\n')
  );
  const sc01Good = verifyLockfileEntries(
    { 'src/App/Shared/BroDesign/BroTokens.swift': goodHash },
    () => goodBuf
  );
  assert('SC-01', 'must catch modified vendored file', sc01Bad.length === 1);
  assert('SC-01', 'must allow matching lockfile hash', sc01Good.length === 0);

  // SC-02: Domain/Application UI import ban
  const sc02Bad = checkSC02('src/Domain/Ledger.swift', 'import Foundation\nimport SwiftUI\n');
  const sc02Good = checkSC02(
    'src/Application/LedgerSession.swift',
    'import Domain\nimport Foundation\nimport Observation\n// import SwiftUI\nlet note = "import UIKit"\n'
  );
  assert('SC-02', 'must catch SwiftUI import in Domain', sc02Bad.length === 1);
  assert('SC-02', 'must allow Foundation/Observation and ignore comments/strings', sc02Good.length === 0);

  // SC-03: Paid Apple Developer entitlements and cloud/push APIs
  const sc03BadSwift = checkSC03Swift(
    'src/App/FinanceApp.swift',
    'import CloudKit\nUIApplication.shared.registerForRemoteNotifications()\n'
  );
  const sc03GoodSwift = checkSC03Swift(
    'src/App/Shared/ScheduleReminderService.swift',
    'import UserNotifications\nlet center = UNUserNotificationCenter.current()\n// registerForRemoteNotifications()\n'
  );
  const sc03BadConfig = checkSC03Config(
    'project.yml',
    'entitlements:\n  properties:\n    aps-environment: development\n'
  );
  const sc03GoodConfig = checkSC03Config(
    'project.yml',
    '# aps-environment is never enabled\nUIFileSharingEnabled: true\n'
  );
  assert('SC-03', 'must catch CloudKit and remote push registration in Swift', sc03BadSwift.length === 2);
  assert('SC-03', 'must allow local UserNotifications in Swift', sc03GoodSwift.length === 0);
  assert('SC-03', 'must catch paid entitlement key in config', sc03BadConfig.length === 1);
  assert('SC-03', 'must allow local config and ignore YAML comments', sc03GoodConfig.length === 0);

  // SC-04: Outbound networking restricted to FXRateSyncService + no URLSession.shared
  const sc04BadOtherFile = checkSC04(
    'src/App/Pages/Home/HomeView.swift',
    'let session = URLSession(configuration: .ephemeral)\n'
  );
  const sc04BadSharedInFX = checkSC04(
    'src/Infrastructure/FX/FXRateSyncService.swift',
    'let (data, _) = try await URLSession.shared.data(from: url)\n'
  );
  const sc04GoodFX = checkSC04(
    'src/Infrastructure/FX/FXRateSyncService.swift',
    'let config = URLSessionConfiguration.ephemeral\nlet session = URLSession(configuration: config)\n'
  );
  const sc04GoodOther = checkSC04(
    'src/App/Pages/Home/HomeView.swift',
    '// URLSession.shared is blocked\nlet label = "URLRequest"\n'
  );
  assert('SC-04', 'must catch URLSession outside FXRateSyncService', sc04BadOtherFile.length === 1);
  assert('SC-04', 'must catch URLSession.shared even in FXRateSyncService', sc04BadSharedInFX.length === 1);
  assert('SC-04', 'must allow ephemeral URLSession in FXRateSyncService', sc04GoodFX.length === 0);
  assert('SC-04', 'must ignore comments and strings in other files', sc04GoodOther.length === 0);

  // SC-05: Block skipped/disabled tests without tracked-skip justification
  const sc05Bad = checkSC05TestSkips(
    'tests/DomainTests/AccountTests.swift',
    '@Test(.disabled())\nfunc testBalance() {}\nthrow XCTSkip("flaky")\n'
  );
  const sc05Good = checkSC05TestSkips(
    'tests/DomainTests/AccountTests.swift',
    '// tracked-skip: #18 awaiting iOS 27 fix\n@Test(.disabled("tracked"))\nfunc testBalance() {}\n// throw XCTSkip("in comment")\n'
  );
  assert('SC-05', 'must catch .disabled() and XCTSkip without tracked-skip', sc05Bad.length === 2);
  assert('SC-05', 'must allow tracked-skip and ignore comments', sc05Good.length === 0);

  // SC-06: Block new Mock/Stub/Fake/URLProtocol types outside tests/Helpers/
  const sc06BadNew = checkSC06TestDoubles(
    'tests/ApplicationTests/LedgerSessionTests.swift',
    'final class MockLedgerStore {}\nfinal class ExtraURLProtocol: URLProtocol {}\n'
  );
  const sc06GoodHelper = checkSC06TestDoubles(
    'tests/Helpers/LeafFXStub.swift',
    'final class StubFXProtocol: URLProtocol {}\n'
  );
  const sc06GoodGrandfathered = checkSC06TestDoubles(
    'tests/InfrastructureTests/FXRateSyncServiceTests.swift',
    'private final class MockFXURLProtocol: URLProtocol, @unchecked Sendable {}\n'
  );
  assert('SC-06', 'must catch new Mock/URLProtocol outside tests/Helpers/', sc06BadNew.length === 2);
  assert('SC-06', 'must allow leaf-replay helpers in tests/Helpers/', sc06GoodHelper.length === 0);
  assert('SC-06', 'must allow grandfathered MockFXURLProtocol', sc06GoodGrandfathered.length === 0);

  // SC-07: Block .tabBarMinimizeBehavior(.onScrollDown) on FAB-bearing TabView shells
  const sc07Bad = checkSC07TabBarMinimize(
    'src/App/Layout/AppShell.swift',
    'TabView { HomeView() }\n  .tabBarMinimizeBehavior(.onScrollDown)\n'
  );
  const sc07Good = checkSC07TabBarMinimize(
    'src/App/Layout/AppShell.swift',
    '// .tabBarMinimizeBehavior(.onScrollDown) is blocked\nTabView { HomeView() }\n  .tint(BroColor.accent)\n'
  );
  assert('SC-07', 'must catch .tabBarMinimizeBehavior(.onScrollDown) in src/', sc07Bad.length === 1);
  assert('SC-07', 'must allow standard TabView and ignore comments', sc07Good.length === 0);

  if (failures.length > 0) {
    console.error('check-invariants self-test FAILED:');
    for (const f of failures) console.error(`  - ${f}`);
    process.exit(1);
  }
  console.log('check-invariants self-test passed (7 rules: SC-01..SC-07).');
  process.exit(0);
}

// --- Main repository scan ---

function runScan() {
  const violations = [];

  // SC-01A: Verify bro-design.lock.json hashes
  const lockPath = path.join(ROOT_DIR, 'bro-design.lock.json');
  if (!fs.existsSync(lockPath)) {
    violations.push({
      rule: 'SC-01',
      file: 'bro-design.lock.json',
      line: 1,
      message: 'bro-design.lock.json is missing.',
    });
  } else {
    const lock = JSON.parse(fs.readFileSync(lockPath, 'utf8'));
    violations.push(
      ...verifyLockfileEntries(lock.files ?? {}, (relPath) => {
        const abs = path.join(ROOT_DIR, relPath);
        return fs.existsSync(abs) ? fs.readFileSync(abs) : null;
      })
    );
  }

  // SC-01B: Run sibling bro-design drift auditor if available
  const auditScript = findBroDesignAuditScript();
  if (auditScript) {
    try {
      const output = execFileSync(process.execPath, [auditScript, ROOT_DIR], {
        encoding: 'utf8',
        stdio: ['ignore', 'pipe', 'pipe'],
      }).trim();
      if (output) console.log(`[SC-01] ${output}`);
    } catch (err) {
      const detail = `${err.stdout ?? ''}\n${err.stderr ?? ''}`.trim();
      violations.push({
        rule: 'SC-01',
        file: 'bro-design-audit.json',
        line: 1,
        message: `bro-design drift audit failed:\n${detail}`,
      });
    }
  } else if (process.env.BRO_DESIGN_REQUIRE_AUDIT === '1') {
    violations.push({
      rule: 'SC-01',
      file: 'bro-design-audit.json',
      line: 1,
      message: 'BRO_DESIGN_REQUIRE_AUDIT=1 set, but bro-design/scripts/audit-drift.mjs was not found.',
    });
  } else {
    console.log('[SC-01] bro-design lockfile verified (sibling bro-design repo not found; skipped external drift scan).');
  }

  // SC-02, SC-03 (Swift), SC-04, SC-07 across src/**/*.swift
  const swiftFiles = walkFiles(path.join(ROOT_DIR, 'src'), (rel) => rel.endsWith('.swift'));
  for (const { rel, full } of swiftFiles) {
    const source = fs.readFileSync(full, 'utf8');
    violations.push(...checkSC02(rel, source));
    violations.push(...checkSC03Swift(rel, source));
    violations.push(...checkSC04(rel, source));
    violations.push(...checkSC07TabBarMinimize(rel, source));
  }

  // SC-05, SC-06 across tests/**/*.swift
  const testSwiftFiles = walkFiles(path.join(ROOT_DIR, 'tests'), (rel) => rel.endsWith('.swift'));
  for (const { rel, full } of testSwiftFiles) {
    const source = fs.readFileSync(full, 'utf8');
    violations.push(...checkSC05TestSkips(rel, source));
    violations.push(...checkSC06TestDoubles(rel, source));
  }

  // SC-03 (Config & entitlements): project.yml and any *.entitlements
  const projectYml = path.join(ROOT_DIR, 'project.yml');
  if (fs.existsSync(projectYml)) {
    violations.push(...checkSC03Config('project.yml', fs.readFileSync(projectYml, 'utf8')));
  }
  const entitlementFiles = walkFiles(ROOT_DIR, (rel) => rel.endsWith('.entitlements'));
  for (const { rel, full } of entitlementFiles) {
    violations.push(...checkSC03Config(rel, fs.readFileSync(full, 'utf8')));
  }

  if (violations.length > 0) {
    console.error(`check-invariants FAILED (${violations.length} violation(s)):`);
    for (const v of violations) {
      console.error(`  [${v.rule}] ${v.file}:${v.line}: ${v.message}`);
    }
    process.exit(1);
  }

  console.log(
    `check-invariants passed (${swiftFiles.length} src + ${testSwiftFiles.length} test Swift files checked, 0 violations).`
  );
}

if (process.argv.includes('--self-test')) {
  runSelfTest();
} else {
  runScan();
}
