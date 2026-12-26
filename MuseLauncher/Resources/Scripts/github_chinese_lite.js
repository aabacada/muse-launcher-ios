/*
 * GitHub Full Simplified Chinese Localizer Engine for 网页多开 (WebMultiOpen)
 * Consumes compiled `setube/github-chinese` v1.9.7+ locale bundle (`globalThis.__githubChineseLocales['zh-CN'].bundle`)
 * supporting '\u001f'-packed RuntimeTables, nested merged arrays, plain objects, page-type routing,
 * contextual rules, regexp rules, attribute rules, labels/listNames/issueTypes, and mobile menus.
 */
(function () {
  if (typeof window === 'undefined' || typeof document === 'undefined') return;

  const TABLE_SEPARATOR = '\u001f';
  const targetLang = window.__webmultiGitHubHansTargetLang === 'en' ? 'en' : 'zh';

  if (window.__webmultiGitHubHansInstalled === true) {
    if (typeof window.__webmultiGitHubSetLang === 'function') {
      window.__webmultiGitHubSetLang(targetLang);
    }
    return;
  }
  window.__webmultiGitHubHansInstalled = true;

  let currentLang = targetLang;
  let observer = null;
  let flushTimer = null;
  let isApplying = false;
  let activePathname = null;
  let activeBundleBuild = null;
  let pageState = null;

  const originals = {
    texts: new WeakMap(),
    attrs: new WeakMap(),
    timeLangs: new WeakMap()
  };

  const IGNORE_TAGS = new Set([
    'SCRIPT', 'STYLE', 'NOSCRIPT', 'TEMPLATE', 'TEXTAREA',
    'CODE', 'PRE', 'KBD', 'SAMP', 'VAR', 'SVG', 'MATH',
    'CANVAS', 'IFRAME', 'OBJECT'
  ]);

  const BASE_IGNORE_SELECTORS = [
    '[translate="no"]',
    '.notranslate',
    '[contenteditable=""]',
    '[contenteditable="true"]',
    '[data-gcn-ignore]',
    '[data-webmulti-tr="1"]',
    '.blob-code',
    '.blob-code-inner',
    '.blob-num',
    '.react-code-lines',
    '.react-code-text',
    '.react-file-line',
    '.js-file-line-container',
    '.markdown-body',
    '.comment-body',
    '.commit-title',
    '.commit-desc',
    '.commit-message',
    '.user-mention',
    '.author',
    '.vcard-fullname',
    '.vcard-username',
    '[itemprop="name"]',
    '[itemprop="additionalName"]',
    '.branch-name',
    '.commit-ref',
    '.react-directory-filename-column',
    '[data-testid="tree-item-link"]',
    '[data-testid="file-name-id"]',
    '[data-testid="repo-name"]',
    '.highlight',
    '.cm-editor'
  ];

  const LABEL_NAME_SELECTOR = '.IssueLabel, .label, [data-testid="issue-label"], [data-testid="label-name"], [data-name]';
  const LABEL_DESC_SELECTOR = '[data-testid="label-description"], .js-label-description, .label-description';
  const LIST_NAME_SELECTOR = '[data-testid="user-list-name"], .js-user-list-menu-content span, [data-view-component="true"].list-name';
  const ISSUE_TYPE_SELECTOR = '[data-testid="issue-type"], [data-testid="issue-type-token"], .issue-type-token';

  const CONTENT_PATTERNS = [
    /^https?:\/\//i,
    /^[\w.+-]+@[\w-]+\.[\w.]+$/,
    /^[0-9a-f]{7,40}$/i,
    /^[@#]\S+$/,
    /^[\w.-]+\/[\w.-]+(?:#\d+)?$/,
    /^\$?\d[\d.,]*\s?[kKmMbB]?\+?$/,
    /^\d[\d.,]*\s?(?:[KMGTP]i?B|bytes?)$/i,
    /^v?\d+(?:\.\d+)+(?:[-+][\w.]+)?$/i
  ];

  // Minimal fallback dictionary if the external locale bundle is ever missing.
  const FALLBACK_ENTRIES = [
    ['Home', '首页'],
    ['Feed', '动态'],
    ['Dashboard', '仪表板'],
    ['Issues', '议题'],
    ['Pull requests', '拉取请求'],
    ['Discussions', '讨论'],
    ['Actions', '操作'],
    ['Projects', '项目'],
    ['Wiki', '维基'],
    ['Security', '安全'],
    ['Insights', '洞察'],
    ['Settings', '设置'],
    ['Code', '代码'],
    ['Explore', '探索'],
    ['Marketplace', '应用市场'],
    ['Repositories', '仓库'],
    ['Notifications', '通知'],
    ['Your profile', '个人资料'],
    ['Your repositories', '我的仓库'],
    ['Your stars', '我的星标'],
    ['Sign out', '退出登录'],
    ['Open menu', '打开菜单'],
    ['Close menu', '关闭菜单']
  ];

  // Page routing tables mirroring setube/github-chinese/src/core/page.ts
  const RESERVED_TOP_PATHS = new Set([
    'about', 'account', 'account_verifications', 'advisories', 'apps', 'auth',
    'codespaces', 'collections', 'community', 'contact', 'copilot', 'customer-stories',
    'dashboard', 'dashboard-feed', 'discussions', 'education', 'enterprise', 'events',
    'explore', 'features', 'feed', 'gist', 'git-guides', 'github-copilot', 'import',
    'issues', 'join', 'login', 'logout', 'marketplace', 'mcp', 'mobile', 'models',
    'move_work', 'new', 'notifications', 'open-source', 'organizations', 'orgs',
    'partners', 'password_reset', 'platform', 'premium-support', 'pricing', 'projects',
    'pulls', 'readme', 'redeem', 'repos', 'resources', 'search', 'security', 'services',
    'session', 'sessions', 'settings', 'showcases', 'signup', 'site', 'sitemap',
    'solutions', 'spark', 'sponsoring', 'sponsors', 'stars', 'team', 'topics',
    'trending', 'trust-center', 'users', 'watching', 'why-github'
  ]);

  const TOP_SUBSECTION = {
    'apps/desktop': ['marketing-pages'],
    'account/organizations': ['new'],
    'resources/events': ['explore'],
    'open-source/sponsors': ['sponsors'],
    'pricing/': ['new']
  };

  const TOP_SECTION = {
    '': ['dashboard'],
    dashboard: ['dashboard'],
    'dashboard-feed': ['dashboard'],
    feed: ['dashboard'],
    explore: ['explore'],
    trending: ['explore'],
    topics: ['explore'],
    collections: ['explore'],
    events: ['explore'],
    showcases: ['explore'],
    notifications: ['notifications'],
    watching: ['notifications'],
    settings: ['settings'],
    search: ['search'],
    new: ['new'],
    import: ['new'],
    move_work: ['new'],
    login: ['auth'],
    logout: ['auth'],
    signup: ['auth'],
    join: ['auth'],
    session: ['auth'],
    sessions: ['auth'],
    password_reset: ['auth'],
    account_verifications: ['auth'],
    codespaces: ['codespaces'],
    copilot: ['copilot'],
    'github-copilot': ['copilot'],
    'git-guides': ['git-guides'],
    marketplace: ['marketplace'],
    platform: ['marketing-pages'],
    services: ['marketing-pages'],
    mobile: ['marketing-pages'],
    apps: ['marketplace'],
    sponsors: ['sponsors'],
    sponsoring: ['sponsors'],
    projects: ['projects'],
    issues: ['issues'],
    pulls: ['pulls'],
    discussions: ['discussions'],
    advisories: ['security'],
    stars: ['profile'],
    repos: ['organization'],
    education: ['education'],
    features: ['features'],
    mcp: ['mcp'],
    account: ['settings'],
    redeem: ['settings']
  };

  const REPO_SECTION = {
    '': ['code'],
    tree: ['code'],
    blob: ['code'],
    blame: ['code'],
    edit: ['code'],
    new: ['code'],
    upload: ['code'],
    delete: ['code'],
    find: ['code'],
    search: ['search'],
    commits: ['commits'],
    commit: ['commits'],
    branches: ['commits'],
    activity: ['commits'],
    compare: ['commits', 'pulls'],
    issues: ['issues'],
    labels: ['issues'],
    milestones: ['issues'],
    milestone: ['issues'],
    pull: ['pulls'],
    pulls: ['pulls'],
    queue: ['pulls'],
    stacks: ['pulls'],
    stack: ['pulls'],
    actions: ['actions'],
    deployments: ['actions'],
    environments: ['actions'],
    runs: ['actions'],
    attestations: ['actions'],
    projects: ['projects'],
    releases: ['releases'],
    tags: ['releases'],
    pkgs: ['packages'],
    packages: ['packages'],
    wiki: ['wiki'],
    discussions: ['discussions'],
    security: ['security'],
    insights: ['insights'],
    pulse: ['insights'],
    graphs: ['insights'],
    network: ['insights'],
    forks: ['insights'],
    community: ['insights'],
    stargazers: ['insights'],
    watchers: ['insights'],
    settings: ['repo-settings'],
    rules: ['repo-settings'],
    fork: ['new'],
    generate: ['new'],
    import: ['new'],
    invitations: ['new'],
    invite_member: ['repo-settings'],
    transfer: ['new'],
    codespaces: ['codespaces'],
    copilot: ['copilot'],
    agents: ['copilot'],
    tasks: ['copilot']
  };

  function classifyPageKeys(pathname) {
    const keys = new Set(['common']);
    const clean = String(pathname || '/').replace(/\/+$/, '') || '/';
    const parts = clean.split('/').filter(Boolean);
    const addAll = function (arr) {
      if (!arr) return;
      for (let i = 0; i < arr.length; i++) keys.add(arr[i]);
    };

    if (parts.length === 0) {
      keys.add('dashboard');
      return keys;
    }

    const first = parts[0].toLowerCase();
    const second = (parts[1] || '').toLowerCase();
    const third = (parts[2] || '').toLowerCase();

    if (parts.length >= 2) {
      const subKey = first + '/' + second;
      if (TOP_SUBSECTION[subKey]) {
        addAll(TOP_SUBSECTION[subKey]);
        return keys;
      }
    }
    if (first === 'pricing' && parts.length === 1) {
      addAll(TOP_SUBSECTION['pricing/']);
      return keys;
    }

    if (first === 'orgs') {
      keys.add('organization');
      if (third === 'settings') keys.add('org-settings');
      else if (third === 'installations' || third === 'apps') keys.add('org-apps');
      else if (third === 'policies') keys.add('org-policies');
      else if (third === 'security') keys.add('org-security');
      else if (third === 'projects') keys.add('projects');
      else if (third === 'discussions') keys.add('discussions');
      else if (third === 'packages') keys.add('packages');
      else if (third === 'insights' || third === 'people' || third === 'teams') {
        keys.add('insights');
        keys.add('organization');
      }
      return keys;
    }

    if (first === 'users') {
      keys.add('profile');
      if (third === 'projects') keys.add('projects');
      else if (third === 'packages') keys.add('packages');
      else if (third === 'followers' || third === 'following') keys.add('profile');
      return keys;
    }

    if (RESERVED_TOP_PATHS.has(first)) {
      addAll(TOP_SECTION[first]);
      if (first === 'settings' && second === 'apps') keys.add('org-apps');
      if (first === 'settings' && second === 'security') keys.add('security');
      if (first === 'enterprise') {
        keys.add('enterprise');
        keys.add('enterprise-actions-policy');
        keys.add('enterprise-ai-usage');
        keys.add('enterprise-security-filters');
      }
      if (first === 'sponsors') keys.add('sponsors');
      if (first === 'marketplace') {
        keys.add('marketplace');
        keys.add('marketplace-install');
        keys.add('marketplace-hook');
      }
      if (first === 'security') {
        keys.add('security');
        keys.add('dependency-insights');
        keys.add('secret-patterns');
      }
      return keys;
    }

    if (parts.length === 1) {
      keys.add('profile');
      keys.add('organization');
      return keys;
    }

    // Repository path: /{owner}/{repo}/{section?}
    keys.add('repository');
    const secKey = parts[2] ? third : '';
    addAll(REPO_SECTION[secKey] || ['code']);
    if (secKey === 'security' || secKey === 'network') {
      keys.add('dependency-insights');
      keys.add('secret-patterns');
      keys.add('license-policy');
    }
    if (secKey === 'issues' || secKey === 'pulls' || secKey === 'pull') {
      keys.add('issues');
      keys.add('pulls');
    }
    return keys;
  }

  function addEntries(target, table) {
    if (!table) return;
    if (typeof table === 'string') {
      const items = table.split(TABLE_SEPARATOR);
      for (let i = 1; i < items.length; i += 2) {
        const key = items[i - 1];
        if (key && !target.has(key)) {
          target.set(key, items[i]);
        }
      }
      return;
    }
    if (Array.isArray(table)) {
      for (let i = 0; i < table.length; i++) {
        addEntries(target, table[i]);
      }
      return;
    }
    if (typeof table === 'object') {
      const keys = Object.keys(table);
      for (let i = 0; i < keys.length; i++) {
        const key = keys[i];
        const val = table[key];
        if (typeof val === 'string' && !target.has(key)) {
          target.set(key, val);
        }
      }
    }
  }

  function getLocaleRegistration() {
    const scope = typeof globalThis !== 'undefined' ? globalThis : window;
    const reg = scope && scope.__githubChineseLocales;
    return reg && reg['zh-CN'] ? reg['zh-CN'] : null;
  }

  function normalizeText(raw) {
    return raw.replace(/\s+/g, ' ').trim();
  }

  function buildPageState(pathname) {
    const reg = getLocaleRegistration();
    const activeKeys = classifyPageKeys(pathname);
    const exactMap = new Map();
    const labelsMap = new Map();
    const labelDescMap = new Map();
    const issueTypesMap = new Map();
    const listNamesMap = new Map();
    const regexpRules = [];
    const labelRegexp = [];
    const contextualRules = [];
    const attributeRules = [];
    const extraIgnore = [];

    if (reg && Array.isArray(reg.bundle)) {
      // Load global label/list/issueType dictionaries from all modules first.
      for (let i = 0; i < reg.bundle.length; i++) {
        const entry = reg.bundle[i];
        if (!Array.isArray(entry) || entry.length < 2) continue;
        const pageKey = entry[0];
        const dict = entry[1];
        if (!dict || typeof dict !== 'object') continue;

        addEntries(labelsMap, dict.labels);
        addEntries(labelDescMap, dict.labelDescriptions);
        addEntries(issueTypesMap, dict.issueTypes);
        addEntries(listNamesMap, dict.listNames);
        if (Array.isArray(dict.labelRegexp)) {
          for (let j = 0; j < dict.labelRegexp.length; j++) {
            const rule = dict.labelRegexp[j];
            if (Array.isArray(rule) && rule[0] instanceof RegExp) labelRegexp.push(rule);
          }
        }

        const isActive = activeKeys.has(pageKey);
        if (isActive) {
          addEntries(exactMap, dict.static);
          addEntries(exactMap, dict.scoped);
          if (Array.isArray(dict.regexp)) {
            for (let j = 0; j < dict.regexp.length; j++) {
              const rule = dict.regexp[j];
              if (Array.isArray(rule) && rule[0] instanceof RegExp) regexpRules.push(rule);
            }
          }
          if (Array.isArray(dict.contextual)) {
            for (let j = 0; j < dict.contextual.length; j++) {
              const rule = dict.contextual[j];
              if (Array.isArray(rule) && typeof rule[0] === 'string' && rule[1]) {
                const map = new Map();
                addEntries(map, rule[1]);
                if (map.size > 0) {
                  contextualRules.push({ selector: rule[0], map: map });
                }
              }
            }
          }
          if (Array.isArray(dict.attributeRules)) {
            for (let j = 0; j < dict.attributeRules.length; j++) {
              const rule = dict.attributeRules[j];
              if (
                Array.isArray(rule) &&
                typeof rule[0] === 'string' &&
                typeof rule[1] === 'string' &&
                rule[2] instanceof RegExp
              ) {
                attributeRules.push(rule);
              }
            }
          }
          if (Array.isArray(dict.ignore)) {
            for (let j = 0; j < dict.ignore.length; j++) {
              if (typeof dict.ignore[j] === 'string' && dict.ignore[j]) {
                extraIgnore.push(dict.ignore[j]);
              }
            }
          }
        }
      }
    }

    // Ensure essential fallback entries are always present even without bundle or if omitted.
    for (let i = 0; i < FALLBACK_ENTRIES.length; i++) {
      const k = FALLBACK_ENTRIES[i][0];
      if (!exactMap.has(k)) exactMap.set(k, FALLBACK_ENTRIES[i][1]);
    }

    // Also include high-frequency mobile drawer/menu terms as safety net.
    const menuExtras = [
      ['Your profile', '个人资料'],
      ['Your repositories', '我的仓库'],
      ['Your projects', '我的项目'],
      ['Your packages', '我的软件包'],
      ['Your stars', '我的星标'],
      ['Your gists', '我的代码片段'],
      ['Your organizations', '我的组织'],
      ['Your enterprises', '我的企业'],
      ['Your sponsors', '我的赞助'],
      ['Your Copilot', '我的 Copilot'],
      ['Set status', '设置状态'],
      ['Edit status', '编辑状态'],
      ['Clear status', '清除状态'],
      ['Feature preview', '功能预览'],
      ['Try Enterprise', '试用企业版'],
      ['Upgrade', '升级'],
      ['GitHub Support', 'GitHub 支持'],
      ['GitHub Docs', 'GitHub 文档'],
      ['GitHub Community', 'GitHub 社区'],
      ['Sign out', '退出登录'],
      ['Switch account', '切换账号'],
      ['Add account', '添加账号'],
      ['All repositories', '全部仓库'],
      ['Top repositories', '常用仓库'],
      ['Recent repositories', '最近仓库'],
      ['Show more', '显示更多'],
      ['Show less', '收起'],
      ['Create new', '新建'],
      ['New repository', '新建仓库'],
      ['Import repository', '导入仓库'],
      ['New codespace', '新建 Codespace'],
      ['New gist', '新建代码片段'],
      ['New organization', '新建组织'],
      ['New project', '新建项目'],
      ['New issue', '新建议题'],
      ['New pull request', '新建拉取请求'],
      ['New discussion', '新建讨论']
    ];
    for (let i = 0; i < menuExtras.length; i++) {
      if (!exactMap.has(menuExtras[i][0])) exactMap.set(menuExtras[i][0], menuExtras[i][1]);
    }

    const ignoreSelector = extraIgnore.length
      ? BASE_IGNORE_SELECTORS.concat(extraIgnore).join(',')
      : BASE_IGNORE_SELECTORS.join(',');

    activePathname = pathname;
    activeBundleBuild = reg ? (reg.build || 'loaded') : 'fallback';
    pageState = {
      exactMap: exactMap,
      labelsMap: labelsMap,
      labelDescMap: labelDescMap,
      issueTypesMap: issueTypesMap,
      listNamesMap: listNamesMap,
      regexpRules: regexpRules,
      labelRegexp: labelRegexp,
      contextualRules: contextualRules,
      attributeRules: attributeRules,
      ignoreSelector: ignoreSelector
    };
    return pageState;
  }

  function ensurePageState() {
    const pathname = (window.location && window.location.pathname) || '/';
    const reg = getLocaleRegistration();
    const build = reg ? (reg.build || 'loaded') : 'fallback';
    if (!pageState || activePathname !== pathname || activeBundleBuild !== build) {
      return buildPageState(pathname);
    }
    return pageState;
  }

  function shouldSkipElement(el, st) {
    if (!el || el.nodeType !== 1) return false;
    const tag = el.tagName;
    if (IGNORE_TAGS.has(tag)) return true;
    try {
      if (el.matches && el.matches(st.ignoreSelector)) return true;
    } catch (_) {}
    return false;
  }

  function isLikelyContentValue(trimmed) {
    if (!trimmed || trimmed.length > 240) return true;
    if (!/[A-Za-z]/.test(trimmed)) return true;
    for (let i = 0; i < CONTENT_PATTERNS.length; i++) {
      if (CONTENT_PATTERNS[i].test(trimmed)) return true;
    }
    return false;
  }

  function applyRegExpRules(trimmed, rules) {
    for (let i = 0; i < rules.length; i++) {
      const rule = rules[i];
      const re = rule[0];
      const repl = rule[1];
      try {
        if (!re.test(trimmed)) continue;
        if (typeof repl === 'function') {
          const out = trimmed.replace(re, function () {
            const args = [];
            for (let a = 0; a < arguments.length - 2; a++) args.push(arguments[a]);
            return repl.apply(null, args);
          });
          if (typeof out === 'string' && out !== trimmed && out !== 'undefined') return out;
        } else if (typeof repl === 'string') {
          const out = trimmed.replace(re, repl);
          if (out !== trimmed) return out;
        }
      } catch (_) {}
    }
    return null;
  }

  function lookupContextual(el, trimmed, st) {
    if (!el || !el.closest || !st.contextualRules.length) return null;
    for (let i = 0; i < st.contextualRules.length; i++) {
      const rule = st.contextualRules[i];
      const hit = rule.map.get(trimmed);
      if (hit === undefined) continue;
      try {
        if (el.matches(rule.selector) || el.closest(rule.selector)) {
          return hit;
        }
      } catch (_) {}
    }
    return null;
  }

  function lookupSpecialRegions(el, trimmed, st) {
    if (!el || !el.closest) return null;
    try {
      if (st.labelsMap.size && (el.matches(LABEL_NAME_SELECTOR) || el.closest(LABEL_NAME_SELECTOR))) {
        const hit = st.labelsMap.get(trimmed);
        if (hit !== undefined) return hit;
      }
      if (st.labelDescMap.size && (el.matches(LABEL_DESC_SELECTOR) || el.closest(LABEL_DESC_SELECTOR))) {
        const hit = st.labelDescMap.get(trimmed);
        if (hit !== undefined) return hit;
        const reHit = applyRegExpRules(trimmed, st.labelRegexp);
        if (reHit !== null) return reHit;
      }
      if (st.issueTypesMap.size && (el.matches(ISSUE_TYPE_SELECTOR) || el.closest(ISSUE_TYPE_SELECTOR))) {
        const hit = st.issueTypesMap.get(trimmed);
        if (hit !== undefined) return hit;
      }
      if (st.listNamesMap.size && (el.matches(LIST_NAME_SELECTOR) || el.closest(LIST_NAME_SELECTOR))) {
        const hit = st.listNamesMap.get(trimmed);
        if (hit !== undefined) return hit;
      }
    } catch (_) {}
    return null;
  }

  function translatePhrase(raw, el, st) {
    if (!raw) return raw;
    const match = raw.match(/^(\s*)([\s\S]*?)(\s*)$/);
    if (!match) return raw;
    const leading = match[1];
    const body = match[2];
    const trailing = match[3];
    const normalized = normalizeText(body);
    if (isLikelyContentValue(normalized)) return raw;

    const ctxHit = lookupContextual(el, normalized, st);
    if (ctxHit !== null && ctxHit !== undefined) return leading + ctxHit + trailing;

    const specialHit = lookupSpecialRegions(el, normalized, st);
    if (specialHit !== null && specialHit !== undefined) return leading + specialHit + trailing;

    const exactHit = st.exactMap.get(normalized);
    if (exactHit !== undefined) return leading + exactHit + trailing;

    // Fallback case-insensitive check for lowercase single/short words in exactMap
    const reHit = applyRegExpRules(normalized, st.regexpRules);
    if (reHit !== null) return leading + reHit + trailing;

    return raw;
  }

  function applyTimeElement(el) {
    if (!el || el.nodeType !== 1) return;
    if (currentLang === 'en') {
      const rec = originals.timeLangs.get(el);
      if (rec !== undefined) {
        if (rec === null) el.removeAttribute('lang');
        else el.setAttribute('lang', rec);
        originals.timeLangs.delete(el);
      }
      return;
    }
    if (!originals.timeLangs.has(el)) {
      originals.timeLangs.set(el, el.hasAttribute('lang') ? el.getAttribute('lang') : null);
    }
    if (el.getAttribute('lang') !== 'zh-CN') {
      el.setAttribute('lang', 'zh-CN');
    }
  }

  function applyTextNode(node, st) {
    if (!node || node.nodeType !== 3) return;
    const cur = node.nodeValue;
    if (!cur) return;
    const rec = originals.texts.get(node);
    if (currentLang === 'en') {
      if (rec && cur === rec.zh) {
        node.nodeValue = rec.orig;
      }
      return;
    }
    if (rec && cur === rec.zh) return;
    const next = translatePhrase(cur, node.parentElement, st);
    if (next !== cur) {
      originals.texts.set(node, { orig: cur, zh: next });
      node.nodeValue = next;
    }
  }

  function applyElementAttrs(el, st) {
    if (!el || el.nodeType !== 1) return;
    const tag = el.tagName;
    if (tag === 'SCRIPT' || tag === 'STYLE') return;
    if (tag === 'RELATIVE-TIME' || tag === 'LOCAL-TIME') {
      applyTimeElement(el);
      return;
    }
    try {
      if (el.matches && el.matches('.notranslate,[translate="no"],[data-gcn-ignore]')) return;
    } catch (_) {}

    const attrs = ['placeholder', 'aria-label', 'title', 'data-confirm'];
    if (tag === 'INPUT') {
      const t = (el.getAttribute('type') || '').toLowerCase();
      if (t === 'submit' || t === 'button' || t === 'reset') {
        attrs.push('value');
      }
    }

    let map = originals.attrs.get(el);

    // Apply selector-scoped attribute rules from setube/github-chinese
    if (currentLang === 'zh' && st.attributeRules.length) {
      for (let i = 0; i < st.attributeRules.length; i++) {
        const rule = st.attributeRules[i];
        try {
          if (!el.matches || !el.matches(rule[0])) continue;
          const attr = rule[1];
          const cur = el.getAttribute(attr);
          if (!cur) continue;
          const rec = map && map[attr];
          if (rec && cur === rec.zh) continue;
          const normalized = normalizeText(cur);
          if (!rule[2].test(normalized)) continue;
          const next = typeof rule[3] === 'function'
            ? normalized.replace(rule[2], function () {
                const args = [];
                for (let a = 0; a < arguments.length - 2; a++) args.push(arguments[a]);
                return rule[3].apply(null, args);
              })
            : normalized.replace(rule[2], rule[3]);
          if (typeof next === 'string' && next !== cur && next !== normalized && next !== 'undefined') {
            if (!map) {
              map = {};
              originals.attrs.set(el, map);
            }
            map[attr] = { orig: cur, zh: next };
            el.setAttribute(attr, next);
          }
        } catch (_) {}
      }
    }

    for (let i = 0; i < attrs.length; i++) {
      const attr = attrs[i];
      const cur = el.getAttribute(attr);
      if (!cur) continue;
      const rec = map && map[attr];
      if (currentLang === 'en') {
        if (rec && cur === rec.zh) {
          el.setAttribute(attr, rec.orig);
        }
        continue;
      }
      if (rec && cur === rec.zh) continue;
      const next = translatePhrase(cur, el, st);
      if (next !== cur) {
        if (!map) {
          map = {};
          originals.attrs.set(el, map);
        }
        map[attr] = { orig: cur, zh: next };
        el.setAttribute(attr, next);
      }
    }
  }

  function walkSubtree(root) {
    if (!root) return;
    const st = ensurePageState();
    isApplying = true;
    try {
      if (root.nodeType === 3) {
        const parent = root.parentElement;
        if (parent && !shouldSkipElement(parent, st)) {
          applyTextNode(root, st);
        }
        return;
      }
      if (root.nodeType !== 1 && root.nodeType !== 9) return;
      const startEl = root.nodeType === 9 ? root.documentElement : root;
      if (!startEl) return;

      applyElementAttrs(startEl, st);
      if (startEl.tagName !== 'SCRIPT' && startEl.tagName !== 'STYLE') {
        const walker = document.createTreeWalker(
          startEl,
          NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT,
          {
            acceptNode: function (node) {
              if (node.nodeType === 1) {
                if (node.tagName === 'RELATIVE-TIME' || node.tagName === 'LOCAL-TIME') {
                  return NodeFilter.FILTER_ACCEPT;
                }
                if (shouldSkipElement(node, st)) {
                  if (node.tagName === 'TEXTAREA' || (node.getAttribute && node.getAttribute('placeholder'))) {
                    applyElementAttrs(node, st);
                  }
                  return NodeFilter.FILTER_REJECT;
                }
                return NodeFilter.FILTER_ACCEPT;
              }
              return NodeFilter.FILTER_ACCEPT;
            }
          }
        );
        let cur = walker.nextNode();
        while (cur) {
          if (cur.nodeType === 1) applyElementAttrs(cur, st);
          else applyTextNode(cur, st);
          cur = walker.nextNode();
        }
      }
    } catch (_) {
    } finally {
      isApplying = false;
    }
  }

  function scheduleWalk(nodes) {
    if (flushTimer) return;
    flushTimer = setTimeout(function () {
      flushTimer = null;
      if (nodes && nodes.length) {
        for (let i = 0; i < nodes.length; i++) walkSubtree(nodes[i]);
      } else {
        walkSubtree(document);
      }
    }, 60);
  }

  function installObserver() {
    if (observer || typeof MutationObserver !== 'function') return;
    const pending = [];
    observer = new MutationObserver(function (mutations) {
      if (isApplying || currentLang !== 'zh') return;
      for (let i = 0; i < mutations.length; i++) {
        const m = mutations[i];
        if (m.type === 'characterData' && m.target) {
          pending.push(m.target);
        } else if (m.type === 'childList' && m.addedNodes) {
          for (let j = 0; j < m.addedNodes.length; j++) {
            pending.push(m.addedNodes[j]);
          }
        }
      }
      if (pending.length && !flushTimer) {
        flushTimer = setTimeout(function () {
          flushTimer = null;
          const batch = pending.splice(0, pending.length);
          const capped = batch.length > 250 ? [document.body || document] : batch;
          for (let k = 0; k < capped.length; k++) walkSubtree(capped[k]);
        }, 60);
      }
    });
    const root = document.documentElement || document.body;
    if (root) {
      observer.observe(root, { childList: true, subtree: true, characterData: true });
    }
  }

  window.__webmultiGitHubSetLang = function (next) {
    const normalized = next === 'en' ? 'en' : 'zh';
    if (normalized === currentLang) {
      if (normalized === 'zh') scheduleWalk();
      return;
    }
    currentLang = normalized;
    walkSubtree(document);
  };

  window.__webmultiGitHubReinstall = function () {
    pageState = null;
    activePathname = null;
    activeBundleBuild = null;
    if (currentLang === 'zh') {
      walkSubtree(document);
    }
  };

  if (currentLang === 'zh') {
    walkSubtree(document);
  }
  installObserver();

  const events = ['turbo:load', 'turbo:render', 'turbo:frame-load', 'pjax:end', 'DOMContentLoaded'];
  for (let i = 0; i < events.length; i++) {
    document.addEventListener(events[i], function () {
      if (currentLang === 'zh') scheduleWalk();
    });
  }
})();
