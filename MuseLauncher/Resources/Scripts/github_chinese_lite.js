/*
 * GitHub Lightweight Simplified Chinese Localizer for 网页多开 (WebMultiOpen)
 * Terminology & ignore selectors modeled after https://github.com/setube/github-chinese (MIT).
 */
(function () {
  if (typeof window === 'undefined' || typeof document === 'undefined') return;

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

  const IGNORE_SELECTORS = [
    '[translate="no"]',
    '.notranslate',
    '[contenteditable=""]',
    '[contenteditable="true"]',
    '[data-gcn-ignore]',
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
    '.IssueLabel',
    '.react-directory-filename-column',
    '[data-testid="tree-item-link"]',
    '[data-testid="file-name-id"]',
    '[data-testid="repo-name"]',
    '.highlight',
    '.cm-editor'
  ].join(',');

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

  // High-frequency GitHub UI terms (aligned with setube/github-chinese Mainland Simplified Chinese)
  const EXACT_MAP = new Map([
    // Global navigation & header
    ['Home', '首页'],
    ['Feed', '动态'],
    ['Dashboard', '仪表板'],
    ['Issues', '议题'],
    ['Pull requests', '拉取请求'],
    ['Pull Requests', '拉取请求'],
    ['Discussions', '讨论'],
    ['Actions', '操作'],
    ['Projects', '项目'],
    ['Models', '模型'],
    ['Wiki', '维基'],
    ['Security', '安全'],
    ['Insights', '洞察'],
    ['Settings', '设置'],
    ['Code', '代码'],
    ['Agents', '智能体'],
    ['Explore', '探索'],
    ['Marketplace', '应用市场'],
    ['Trending', '热门'],
    ['Topics', '主题'],
    ['Collections', '合集'],
    ['Events', '活动'],
    ['GitHub Sponsors', 'GitHub 赞助'],
    ['Sponsors', '赞助'],
    ['Notifications', '通知'],
    ['Repositories', '仓库'],
    ['Codespaces', 'Codespaces'],
    ['Packages', '软件包'],
    ['Gists', '代码片段'],
    ['Copilot', 'Copilot'],
    ['Menu', '菜单'],
    ['Open menu', '打开菜单'],
    ['Close menu', '关闭菜单'],
    ['Global navigation', '全局导航'],
    ['Skip to content', '跳转到主要内容'],
    ['Type / to search', '输入 / 进行搜索'],
    ['Search GitHub', '搜索 GitHub'],
    ['Search or jump to...', '搜索或跳转…'],
    ['Search or jump to…', '搜索或跳转…'],
    ['Search', '搜索'],
    ['Create new...', '新建…'],
    ['Create new…', '新建…'],
    ['New repository', '新建仓库'],
    ['Import repository', '导入仓库'],
    ['New codespace', '新建 Codespace'],
    ['New gist', '新建代码片段'],
    ['New organization', '新建组织'],
    ['New project', '新建项目'],
    ['New issue', '新建议题'],
    ['New pull request', '新建拉取请求'],
    ['Your profile', '你的个人主页'],
    ['Your repositories', '你的仓库'],
    ['Your organizations', '你的组织'],
    ['Your enterprises', '你的企业'],
    ['Your projects', '你的项目'],
    ['Your stars', '你的星标'],
    ['Your gists', '你的代码片段'],
    ['Your sponsors', '你的赞助'],
    ['Feature preview', '功能预览'],
    ['Help', '帮助'],
    ['Sign in', '登录'],
    ['Sign up', '注册'],
    ['Sign out', '退出登录'],
    ['Try Enterprise', '试用企业版'],
    ['Upgrade', '升级'],
    ['Pricing', '定价'],
    ['Docs', '文档'],
    ['Documentation', '文档'],
    ['Support', '支持'],
    ['Contact', '联系我们'],
    ['Status', '状态'],
    ['Terms', '条款'],
    ['Privacy', '隐私'],
    ['Manage cookies', '管理 Cookie'],
    ['Do not share my personal information', '不要分享我的个人信息'],

    // Dashboard & Feed
    ['Top Repositories', '常用仓库'],
    ['Top repositories', '常用仓库'],
    ['Recent activity', '近期活动'],
    ['Find a repository...', '查找仓库…'],
    ['Find a repository…', '查找仓库…'],
    ['Show more', '显示更多'],
    ['Show less', '收起'],
    ['Load more', '加载更多'],
    ['For you', '为你推荐'],
    ['Following', '正在关注'],
    ['Followers', '关注者'],
    ['Follow', '关注'],
    ['Unfollow', '取消关注'],
    ['Latest changes', '最新变更'],
    ['Explore repositories', '探索仓库'],
    ['View changelog', '查看更新日志'],
    ['Changelog', '更新日志'],
    ['Filter', '筛选'],
    ['Clear filter', '清除筛选'],
    ['Filters', '筛选条件'],
    ['Sort', '排序'],
    ['Sort by', '排序方式'],
    ['Reset', '重置'],
    ['Apply', '应用'],
    ['All', '全部'],
    ['None', '无'],
    ['New', '新建'],
    ['Start a new repository', '创建新仓库'],
    ['More', '更多'],
    ['Less', '更少'],

    // Repository Header & Actions
    ['Watch', '关注'],
    ['Watching', '关注中'],
    ['Unwatch', '取消关注'],
    ['Fork', '复刻'],
    ['Forks', '复刻'],
    ['Forked from', '复刻自'],
    ['Star', '星标'],
    ['Starred', '已加星标'],
    ['Stars', '星标'],
    ['Unstar', '取消星标'],
    ['Pin', '置顶'],
    ['Unpin', '取消置顶'],
    ['Pinned', '已置顶'],
    ['Sponsor', '赞助'],
    ['Public', '公开'],
    ['Private', '私有'],
    ['Internal', '内部'],
    ['Archived', '已归档'],
    ['Public archive', '公开归档'],
    ['Private archive', '私有归档'],
    ['Template', '模板'],
    ['Public template', '公开模板'],
    ['Use this template', '使用此模板'],
    ['Compare', '比较'],
    ['Sync fork', '同步复刻'],
    ['Contribute', '贡献'],
    ['Open in github.dev', '在 github.dev 中打开'],
    ['Open with GitHub Desktop', '使用 GitHub Desktop 打开'],
    ['Download ZIP', '下载 ZIP'],
    ['Clone', '克隆'],
    ['Local', '本地'],
    ['HTTPS', 'HTTPS'],
    ['SSH', 'SSH'],
    ['GitHub CLI', 'GitHub CLI'],
    ['Copy url to clipboard', '复制链接到剪贴板'],
    ['Copy', '复制'],
    ['Copied!', '已复制！'],
    ['Copied', '已复制'],
    ['Branches', '分支'],
    ['Branch', '分支'],
    ['Tags', '标签'],
    ['Tag', '标签'],
    ['View all branches', '查看所有分支'],
    ['View all tags', '查看所有标签'],
    ['Switch branches/tags', '切换分支/标签'],
    ['Go to file', '转到文件'],
    ['Add file', '添加文件'],
    ['Create new file', '创建新文件'],
    ['Upload files', '上传文件'],
    ['Raw', '原始内容'],
    ['Blame', '追溯'],
    ['History', '历史记录'],
    ['Edit', '编辑'],
    ['Edit file', '编辑文件'],
    ['Preview', '预览'],
    ['Download', '下载'],
    ['Download raw file', '下载原始文件'],
    ['Delete', '删除'],
    ['Delete file', '删除文件'],
    ['Delete this file', '删除此文件'],
    ['Permalink', '永久链接'],
    ['Line', '行'],
    ['Lines', '行'],
    ['Commit', '提交'],
    ['Commits', '提交'],
    ['View commit details', '查看提交详情'],
    ['Latest commit', '最新提交'],
    ['Files', '文件'],
    ['Folders', '文件夹'],
    ['Name', '名称'],
    ['Last commit message', '最新提交说明'],
    ['Last commit date', '最新提交时间'],
    ['Parent directory', '上级目录'],
    ['No description, website, or topics provided.', '未提供描述、网站或主题。'],
    ['About', '关于'],
    ['Releases', '发行版'],
    ['Release', '发行版'],
    ['Latest', '最新'],
    ['Pre-release', '预发布'],
    ['Draft', '草稿'],
    ['Assets', '资产文件'],
    ['Source code (zip)', '源代码 (zip)'],
    ['Source code (tar.gz)', '源代码 (tar.gz)'],
    ['No releases published', '尚未发布任何发行版'],
    ['Create a new release', '创建新发行版'],
    ['Packages', '软件包'],
    ['No packages published', '尚未发布任何软件包'],
    ['Contributors', '贡献者'],
    ['Languages', '语言'],
    ['Deployments', '部署'],
    ['Environments', '环境'],
    ['Activity', '活动'],
    ['Custom properties', '自定义属性'],
    ['Readme', '自述文件'],
    ['README', '自述文件'],
    ['License', '许可证'],
    ['View license', '查看许可证'],
    ['Contributing', '贡献指南'],
    ['Code of conduct', '行为准则'],
    ['Security policy', '安全策略'],
    ['Citation', '引用'],
    ['Report repository', '举报仓库'],
    ['Repository files navigation', '仓库文件导航'],
    ['Outline', '大纲'],
    ['Table of contents', '目录'],

    // Repository Settings & Danger Zone
    ['General', '常规'],
    ['Access', '访问权限'],
    ['Collaborators', '协作者'],
    ['Collaborators and teams', '协作者与团队'],
    ['Moderation options', '管理选项'],
    ['Interaction limits', '互动限制'],
    ['Code review limits', '代码审查限制'],
    ['Code and automation', '代码与自动化'],
    ['Rules', '规则'],
    ['Rulesets', '规则集'],
    ['Webhooks', 'Webhooks'],
    ['Code security', '代码安全'],
    ['Code security and analysis', '代码安全与分析'],
    ['Secrets and variables', '密钥与变量'],
    ['Deploy keys', '部署密钥'],
    ['Pages', 'Pages'],
    ['Integrations', '集成'],
    ['GitHub Apps', 'GitHub 应用'],
    ['Danger Zone', '危险操作区'],
    ['Repository name', '仓库名称'],
    ['Rename', '重命名'],
    ['Default branch', '默认分支'],
    ['Features', '功能特性'],
    ['Template repository', '模板仓库'],
    ['Include all branches', '包含所有分支'],
    ['Automatically delete head branches', '自动删除源分支'],
    ['Change visibility', '更改可见性'],
    ['Change repository visibility', '更改仓库可见性'],
    ['Transfer', '转移'],
    ['Transfer ownership', '转移所有权'],
    ['Archive this repository', '归档此仓库'],
    ['Unarchive this repository', '取消归档此仓库'],
    ['Delete this repository', '删除此仓库'],
    ['Save', '保存'],
    ['Save changes', '保存更改'],
    ['Cancel', '取消'],
    ['Confirm', '确认'],
    ['Close', '关闭'],
    ['Open', '开启'],
    ['Back', '返回'],
    ['Next', '下一页'],
    ['Previous', '上一页'],
    ['Done', '完成'],
    ['OK', '确定'],
    ['Yes', '是'],
    ['No', '否'],
    ['Submit', '提交'],
    ['Update', '更新'],
    ['Remove', '移除'],
    ['Add', '添加'],
    ['Create', '创建'],
    ['Enable', '启用'],
    ['Disable', '禁用'],
    ['Enabled', '已启用'],
    ['Disabled', '已禁用'],
    ['Loading...', '加载中…'],
    ['Loading…', '加载中…'],
    ['Retry', '重试'],
    ['Refresh', '刷新'],
    ['Share', '分享'],
    ['View all', '查看全部'],
    ['See all', '查看全部'],
    ['Learn more', '了解更多'],
    ['Select all', '全选'],
    ['Clear', '清除'],
    ['Reset', '重置'],

    // Issues & Pull Requests
    ['Open', '开启'],
    ['Opened', '已开启'],
    ['Closed', '已关闭'],
    ['Merged', '已合并'],
    ['Reopen', '重新开启'],
    ['Reopen issue', '重新开启议题'],
    ['Reopen pull request', '重新开启拉取请求'],
    ['Close issue', '关闭议题'],
    ['Close pull request', '关闭拉取请求'],
    ['Close with comment', '留言并关闭'],
    ['Comment', '评论'],
    ['Comments', '评论'],
    ['Leave a comment', '添加评论'],
    ['Write', '编辑'],
    ['Reply', '回复'],
    ['Quote reply', '引用回复'],
    ['Edit comment', '编辑评论'],
    ['Hide', '隐藏'],
    ['Minimize', '折叠'],
    ['Pin issue', '置顶议题'],
    ['Transfer issue', '转移议题'],
    ['Lock conversation', '锁定对话'],
    ['Unlock conversation', '解锁对话'],
    ['Subscribe', '订阅'],
    ['Unsubscribe', '取消订阅'],
    ['You’re receiving notifications because you’re subscribed to this thread.', '你正在接收此主题的通知。'],
    ['Assignees', '负责人'],
    ['No one assigned', '未指派负责人'],
    ['No one—assign yourself', '暂无—指派给自己'],
    ['assign yourself', '指派给自己'],
    ['Labels', '标签'],
    ['None yet', '暂无'],
    ['No milestone', '无里程碑'],
    ['Milestone', '里程碑'],
    ['Milestones', '里程碑'],
    ['Development', '开发'],
    ['Reviewers', '审查者'],
    ['No reviews', '暂无审查'],
    ['Approve', '批准'],
    ['Approved', '已批准'],
    ['Request changes', '请求更改'],
    ['Changes requested', '已请求更改'],
    ['Review changes', '审查更改'],
    ['Files changed', '文件变更'],
    ['Conversation', '对话'],
    ['Checks', '检查'],
    ['All checks have passed', '所有检查均已通过'],
    ['Some checks were not successful', '部分检查未通过'],
    ['Merge pull request', '合并拉取请求'],
    ['Confirm merge', '确认合并'],
    ['Squash and merge', '压缩并合并'],
    ['Rebase and merge', '变基并合并'],
    ['Auto-merge', '自动合并'],
    ['Enable auto-merge', '启用自动合并'],
    ['Create pull request', '创建拉取请求'],
    ['Ready for review', '标记为可审查'],
    ['Convert to draft', '转为草稿'],
    ['Revert', '还原'],
    ['No results matched your search.', '没有匹配你搜索的结果。'],
    ['Try adjusting your search or filter to find what you are looking for.', '请尝试调整搜索词或筛选条件。'],
    ['Welcome to issues!', '欢迎使用议题！'],
    ['Author', '作者'],
    ['Assignee', '负责人'],
    ['Label', '标签'],
    ['Type', '类型'],
    ['Newest', '最新'],
    ['Oldest', '最早'],
    ['Most commented', '最多评论'],
    ['Least commented', '最少评论'],
    ['Recently updated', '最近更新'],
    ['Least recently updated', '最早更新'],
    ['Best match', '最佳匹配'],
    ['Most stars', '最多星标'],
    ['Fewest stars', '最少星标'],
    ['Most forks', '最多复刻'],
    ['Fewest forks', '最少复刻'],
    ['Mark as read', '标记为已读'],
    ['Mark all as read', '全部标记为已读'],
    ['Done', '已完成'],
    ['Save for later', '稍后查看'],

    // Actions & Workflows
    ['All workflows', '所有工作流'],
    ['Workflows', '工作流'],
    ['New workflow', '新建工作流'],
    ['Management', '管理'],
    ['Caches', '缓存'],
    ['Attestations', '证明'],
    ['Runners', '运行器'],
    ['Run workflow', '运行工作流'],
    ['Re-run jobs', '重新运行任务'],
    ['Re-run all jobs', '重新运行所有任务'],
    ['Re-run failed jobs', '重新运行失败的任务'],
    ['Cancel workflow', '取消工作流'],
    ['Delete workflow run', '删除工作流运行记录'],
    ['Artifacts', '构件'],
    ['Summary', '摘要'],
    ['Jobs', '任务'],
    ['Status', '状态'],
    ['Event', '事件'],
    ['Actor', '触发者'],
    ['Total duration', '总耗时'],
    ['Succeeded', '已成功'],
    ['Success', '成功'],
    ['Failure', '失败'],
    ['Failed', '失败'],
    ['Cancelled', '已取消'],
    ['Queued', '排队中'],
    ['In progress', '运行中'],
    ['Skipped', '已跳过'],
    ['Pending', '等待中'],
    ['Use workflow from', '使用工作流分支'],
    ['Download log archive', '下载日志归档'],
    ['View raw logs', '查看原始日志'],
    ['Usage', '用量'],
    ['Build', '构建'],

    // Profile & Stars
    ['Overview', '概览'],
    ['Popular repositories', '热门仓库'],
    ['Edit profile', '编辑个人资料'],
    ['Achievements', '成就'],
    ['Organizations', '组织'],
    ['Highlights', '亮点'],
    ['Block or report', '屏蔽或举报'],
    ['Contributions', '贡献'],
    ['Contribution activity', '贡献活动'],
    ['Show more activity', '显示更多活动'],
    ['Lists', '列表'],
    ['Create list', '创建列表'],
    ['Sort by', '排序方式'],
    ['Recently starred', '最近加星'],
    ['Recently active', '最近活跃'],
    ['Name', '名称'],
    ['All types', '所有类型'],
    ['Sources', '原创'],
    ['Archived', '已归档'],
    ['Can be sponsored', '可赞助'],
    ['Mirrors', '镜像'],
    ['Templates', '模板'],
    ['All languages', '所有语言'],
    ['Public', '公开'],
    ['Private', '私有'],
    ['Select language', '选择语言'],
    ['Select type', '选择类型'],

    // Search & Explore
    ['Users', '用户'],
    ['Commits', '提交'],
    ['Topics', '主题'],
    ['Wikis', '维基'],
    ['Advanced search', '高级搜索'],
    ['Code results', '代码结果'],
    ['Repository results', '仓库结果'],
    ['See what the GitHub community is most excited about today.', '看看今天 GitHub 社区最关注的内容。'],
    ['Spoken Language:', '口语语言：'],
    ['Language:', '编程语言：'],
    ['Date range:', '时间范围：'],
    ['Today', '今天'],
    ['This week', '本周'],
    ['This month', '本月'],
    ['Any', '不限'],

    // Common phrases & auth
    ['Username or email address', '用户名或电子邮箱'],
    ['Password', '密码'],
    ['Forgot password?', '忘记密码？'],
    ['New to GitHub?', '第一次使用 GitHub？'],
    ['Create an account', '创建账号'],
    ['Signed in as', '当前登录：'],
    ['Account', '账号'],
    ['Appearance', '外观'],
    ['Accessibility', '无障碍'],
    ['Emails', '邮箱'],
    ['Password and authentication', '密码与身份验证'],
    ['Sessions', '会话'],
    ['SSH and GPG keys', 'SSH 与 GPG 密钥'],
    ['Developer settings', '开发者设置'],
    ['Personal access tokens', '个人访问令牌'],
    ['Saved replies', '保存的回复'],
    ['Scheduled reminders', '定时提醒'],
    ['Billing and plans', '账单与套餐'],
    ['Security log', '安全日志'],
    ['Set status', '设置状态'],
    ['Edit status', '编辑状态'],
    ['Clear status', '清除状态'],
    ['Enter your comment here...', '在此输入评论…'],
    ['Enter your comment here…', '在此输入评论…'],
    ['Add a title', '添加标题'],
    ['Add a description', '添加描述'],
    ['Filter by author', '按作者筛选'],
    ['Filter by label', '按标签筛选'],
    ['Filter by milestone', '按里程碑筛选'],
    ['Filter by assignee', '按负责人筛选'],
    ['Filter by reviews', '按审查状态筛选'],
    ['Newest first', '最新优先'],
    ['Oldest first', '最早优先'],
    ['Yesterday', '昨天'],
    ['Just now', '刚刚'],
    ['Go to', '转到'],
    ['View', '查看'],
    ['Open in', '打开方式'],
    ['Manage', '管理'],
    ['Configure', '配置'],
    ['Save', '保存'],
    ['Delete', '删除'],
    ['Create', '创建'],
    ['Update', '更新'],
    ['Copy link', '复制链接'],
    ['Copy path', '复制路径'],
    ['Copy permalink', '复制永久链接'],
    ['Expand', '展开'],
    ['Collapse', '折叠'],
    ['Expand all', '全部展开'],
    ['Collapse all', '全部折叠'],
    ['Wrap lines', '自动换行'],
    ['No wrap', '不换行'],
    ['Show whitespace changes', '显示空白字符更改'],
    ['Hide whitespace changes', '隐藏空白字符更改'],
    ['Unified', '统一视图'],
    ['Split', '拆分视图'],
    ['Viewed', '已查看'],
    ['Mark as viewed', '标记为已查看']
  ]);

  const EXACT_LOWER_MAP = new Map();
  EXACT_MAP.forEach((zh, en) => {
    EXACT_LOWER_MAP.set(en.toLowerCase(), zh);
  });

  const REGEX_RULES = [
    [/^([\d.,]+[kKmMbB]?)\s+Commits?$/i, '$1 次提交'],
    [/^([\d.,]+[kKmMbB]?)\s+Branches$/i, '$1 个分支'],
    [/^([\d.,]+[kKmMbB]?)\s+Branch$/i, '$1 个分支'],
    [/^([\d.,]+[kKmMbB]?)\s+Tags$/i, '$1 个标签'],
    [/^([\d.,]+[kKmMbB]?)\s+Tag$/i, '$1 个标签'],
    [/^([\d.,]+[kKmMbB]?)\s+Releases?$/i, '$1 个发行版'],
    [/^([\d.,]+[kKmMbB]?)\s+Contributors?$/i, '$1 位贡献者'],
    [/^([\d.,]+[kKmMbB]?)\s+stars?$/i, '$1 星标'],
    [/^([\d.,]+[kKmMbB]?)\s+forks?$/i, '$1 复刻'],
    [/^([\d.,]+[kKmMbB]?)\s+watching$/i, '$1 关注'],
    [/^([\d.,]+[kKmMbB]?)\s+followers?$/i, '$1 位关注者'],
    [/^([\d.,]+[kKmMbB]?)\s+following$/i, '$1 正在关注'],
    [/^([\d.,]+[kKmMbB]?)\s+Open$/i, '$1 个开启'],
    [/^([\d.,]+[kKmMbB]?)\s+Closed$/i, '$1 个已关闭'],
    [/^([\d.,]+[kKmMbB]?)\s+comments?$/i, '$1 条评论'],
    [/^([\d.,]+[kKmMbB]?)\s+results?$/i, '$1 条结果'],
    [/^([\d.,]+[kKmMbB]?)\s+repositor(?:y|ies)$/i, '$1 个仓库'],
    [/^([\d.,]+[kKmMbB]?)\s+files? changed$/i, '$1 个文件变更'],
    [/^([\d.,]+[kKmMbB]?)\s+workflow runs?$/i, '$1 次工作流运行'],
    [/^([\d.,]+[kKmMbB]?)\s+assets?$/i, '$1 个资产文件'],
    [/^([\d.,]+[kKmMbB]?)\s+packages?$/i, '$1 个软件包'],
    [/^([\d.,]+[kKmMbB]?)\s+discussions?$/i, '$1 条讨论'],
    [/^([\d.,]+[kKmMbB]?)\s+projects?$/i, '$1 个项目'],
    [/^([\d.,]+)\s+seconds? ago$/i, '$1 秒前'],
    [/^([\d.,]+)\s+minutes? ago$/i, '$1 分钟前'],
    [/^([\d.,]+)\s+hours? ago$/i, '$1 小时前'],
    [/^([\d.,]+)\s+days? ago$/i, '$1 天前'],
    [/^([\d.,]+)\s+weeks? ago$/i, '$1 周前'],
    [/^([\d.,]+)\s+months? ago$/i, '$1 个月前'],
    [/^([\d.,]+)\s+years? ago$/i, '$1 年前'],
    [/^Updated\s+(.+)$/i, (_, rest) => `更新于 ${translatePhrase(rest)}`],
    [/^Created\s+(.+)$/i, (_, rest) => `创建于 ${translatePhrase(rest)}`],
    [/^Opened\s+(.+)$/i, (_, rest) => `开启于 ${translatePhrase(rest)}`],
    [/^Closed\s+(.+)$/i, (_, rest) => `关闭于 ${translatePhrase(rest)}`],
    [/^Merged\s+(.+)$/i, (_, rest) => `合并于 ${translatePhrase(rest)}`],
    [/^Published\s+(.+)$/i, (_, rest) => `发布于 ${translatePhrase(rest)}`],
    [/^Released\s+(.+)$/i, (_, rest) => `发布于 ${translatePhrase(rest)}`],
    [/^Last updated\s+(.+)$/i, (_, rest) => `上次更新于 ${translatePhrase(rest)}`],
    [/^Showing\s+([\d.,]+)\s+available\s+repositories?$/i, '显示 $1 个可用仓库'],
    [/^\+\s*([\d.,]+)\s+contributors?$/i, '+ $1 位贡献者'],
    [/^\+\s*([\d.,]+)\s+releases?$/i, '+ $1 个发行版'],
    [/^View\s+all\s+([\d.,]+)\s+branches$/i, '查看全部 $1 个分支'],
    [/^View\s+all\s+([\d.,]+)\s+tags$/i, '查看全部 $1 个标签'],
    [/^Search\s+(.+?)\s+issues?$/i, '搜索 $1 议题'],
    [/^No\s+(.+?)\s+found\.?$/i, '未找到 $1。'],
    [/^Filter\s+by\s+(.+)$/i, '按 $1 筛选'],
    [/^Star\s+(.+)$/, '给 $1 加星'],
    [/^Unstar\s+(.+)$/, '取消星标 $1'],
    [/^Fork\s+(.+)$/, '复刻 $1']
  ];

  function isLikelyUserContent(trimmed) {
    if (!trimmed || trimmed.length > 220) return true;
    for (let i = 0; i < CONTENT_PATTERNS.length; i++) {
      if (CONTENT_PATTERNS[i].test(trimmed)) return true;
    }
    return false;
  }

  function translatePhrase(raw) {
    if (!raw) return raw;
    const trimmed = raw.trim();
    if (!trimmed || isLikelyUserContent(trimmed)) return raw;

    const exact = EXACT_MAP.get(trimmed);
    if (exact) return raw.replace(trimmed, () => exact);

    const lower = EXACT_LOWER_MAP.get(trimmed.toLowerCase());
    if (lower) return raw.replace(trimmed, () => lower);

    for (let i = 0; i < REGEX_RULES.length; i++) {
      const [re, rep] = REGEX_RULES[i];
      if (re.test(trimmed)) {
        const replaced = typeof rep === 'function' ? trimmed.replace(re, rep) : trimmed.replace(re, rep);
        if (replaced !== trimmed) {
          return raw.replace(trimmed, () => replaced);
        }
      }
    }
    return raw;
  }

  function shouldSkipElement(el) {
    if (!el || el.nodeType !== 1) return true;
    if (IGNORE_TAGS.has(el.tagName)) return true;
    try {
      if (el.closest && el.closest(IGNORE_SELECTORS)) return true;
    } catch (_) {}
    return false;
  }

  function shouldSkipTextNode(node) {
    if (!node || node.nodeType !== 3) return true;
    const val = node.nodeValue;
    if (!val || !val.trim()) return true;
    const parent = node.parentElement;
    if (!parent) return true;
    if (IGNORE_TAGS.has(parent.tagName)) return true;
    // Skip relative-time inner text (we localize via lang="zh-CN")
    if (parent.tagName === 'RELATIVE-TIME' || parent.tagName === 'LOCAL-TIME' || parent.tagName === 'TIME-AGO') {
      return true;
    }
    return shouldSkipElement(parent);
  }

  function applyTextNode(node) {
    if (shouldSkipTextNode(node)) return;
    const cur = node.nodeValue;
    const rec = originals.texts.get(node);
    if (currentLang === 'en') {
      if (rec && cur === rec.zh) {
        node.nodeValue = rec.orig;
      }
      return;
    }
    if (rec && cur === rec.zh) return;
    const next = translatePhrase(cur);
    if (next !== cur) {
      originals.texts.set(node, { orig: cur, zh: next });
      node.nodeValue = next;
    }
  }

  function applyTimeElement(el) {
    if (!el || (el.tagName !== 'RELATIVE-TIME' && el.tagName !== 'LOCAL-TIME')) return;
    if (currentLang === 'zh') {
      if (!originals.timeLangs.has(el)) {
        originals.timeLangs.set(el, el.getAttribute('lang'));
      }
      if (el.getAttribute('lang') !== 'zh-CN') {
        el.setAttribute('lang', 'zh-CN');
      }
    } else if (originals.timeLangs.has(el)) {
      const prev = originals.timeLangs.get(el);
      if (prev == null) el.removeAttribute('lang');
      else el.setAttribute('lang', prev);
    }
  }

  function applyElementAttrs(el) {
    if (!el || el.nodeType !== 1) return;
    const tag = el.tagName;
    if (tag === 'SCRIPT' || tag === 'STYLE') return;
    if (tag === 'RELATIVE-TIME' || tag === 'LOCAL-TIME') {
      applyTimeElement(el);
      return;
    }
    try {
      if (el.matches && (el.matches('.notranslate,[translate="no"],[data-gcn-ignore]'))) return;
    } catch (_) {}

    const attrs = ['placeholder', 'aria-label', 'title'];
    if (tag === 'INPUT') {
      const t = (el.getAttribute('type') || '').toLowerCase();
      if (t === 'submit' || t === 'button' || t === 'reset') {
        attrs.push('value');
      }
    }

    let map = originals.attrs.get(el);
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
      const next = translatePhrase(cur);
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
    isApplying = true;
    try {
      if (root.nodeType === 3) {
        applyTextNode(root);
        return;
      }
      if (root.nodeType !== 1 && root.nodeType !== 9) return;
      const startEl = root.nodeType === 9 ? root.documentElement : root;
      if (!startEl) return;

      applyElementAttrs(startEl);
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
                if (shouldSkipElement(node)) {
                  // Still allow attributes on editable inputs/textareas (e.g. placeholders)
                  if (node.tagName === 'TEXTAREA' || (node.getAttribute && node.getAttribute('placeholder'))) {
                    applyElementAttrs(node);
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
          if (cur.nodeType === 1) applyElementAttrs(cur);
          else applyTextNode(cur);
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
    flushTimer = setTimeout(() => {
      flushTimer = null;
      if (nodes && nodes.length) {
        for (let i = 0; i < nodes.length; i++) walkSubtree(nodes[i]);
      } else {
        walkSubtree(document);
      }
    }, 80);
  }

  function installObserver() {
    if (observer || typeof MutationObserver !== 'function') return;
    const pending = [];
    observer = new MutationObserver((mutations) => {
      if (isApplying) return;
      if (currentLang !== 'zh') return;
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
        flushTimer = setTimeout(() => {
          flushTimer = null;
          const batch = pending.splice(0, pending.length);
          const capped = batch.length > 250 ? [document.body || document] : batch;
          for (let k = 0; k < capped.length; k++) walkSubtree(capped[k]);
        }, 80);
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

  if (currentLang === 'zh') {
    walkSubtree(document);
  }
  installObserver();

  const events = ['turbo:load', 'turbo:render', 'turbo:frame-load', 'pjax:end', 'DOMContentLoaded'];
  for (let i = 0; i < events.length; i++) {
    document.addEventListener(events[i], () => {
      if (currentLang === 'zh') scheduleWalk();
    });
  }
})();
