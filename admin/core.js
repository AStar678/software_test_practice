/* Shared admin state, session, requests and messages */
const ADMIN_TABS = [
  ['employees','员工'], ['hr-access','人事访问'], ['organization','组织调整'], ['positions','展示职位'],
  ['account','管理员账号'], ['company','公司信息'],
  ['history','任务历史'], ['notifications','通知管理'], ['crm-import','客户数据导入']
];
const HR_TABS = [['hr-employees','人事档案'], ['hr-expiry','合同到期'], ['hr-notifications','人事通知'], ['hr-account','本人账号']];
const state = { token: null, user: null, sessionPurpose: 'app', structure: null, employees: [], employeeTotal: 0, editing: null, transferring: null, history: { offset: 0, total: 0 }, notifications: { offset: 0, total: 0 }, tabs: [], hrEmployees: [], hrEmployee: null, hrContracts: [], hrAccess: null, onboardingContext: null };

const $ = (id) => document.getElementById(id);
const esc = (value) => String(value == null ? '' : value).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

let tabGeneration = 0;
const editedInputs = new Set();
$('console').addEventListener('input', event => {
  if (event.target.id) editedInputs.add(event.target.id);
});
function tabFailure() {
  $('tabStatus').textContent = '读取失败，已保留原有内容。';
  $('tabRetry').hidden = false;
}

async function api(method, path, body, options = {}) {
  const headers = { 'Content-Type': 'application/json' };
  if (state.token) headers.Authorization = 'Bearer ' + state.token;
  if (options.key) headers['Idempotency-Key'] = options.key;
  if (options.ifMatch) headers['If-Match'] = options.ifMatch;
  const epoch=state.epoch||0,originTab=state.activeTab;
  const generation = tabGeneration;
  const reading = method === 'GET' || path.endsWith('/employees/search');
  const stale = () => epoch !== (state.epoch || 0) ||
    (reading && (generation !== tabGeneration || originTab !== state.activeTab));
  try {
    const response = await fetch(path, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
    const text = await response.text();
    const payload = text ? JSON.parse(text) : {};
    if(stale()) throw new Error('已离开原页面');
    if (!response.ok) { const error = new Error(payload.message || ('请求失败 ' + response.status)); error.status = response.status; error.code = payload.code;error.details=payload;error.technical=!payload.message; throw error; }
    return { body: payload, headers: response.headers };
  } catch(error) {
    error.epoch=epoch;error.originTab=originTab;
    if (stale()) { error.stale = true; throw error; }
    if (reading && state.tabs.some(([id]) => id === originTab)) tabFailure();
    if(error.status===401||(error.status===403&&state.sessionPurpose==='hr'))exitAdminSession(error);
    throw error;
  }
}

function exitAdminSession(error) {
  if(error.epoch!==(state.epoch||0))return;
  logout();
  state.sessionFailureEpoch=error.epoch;
  $('loginError').textContent=safeAdminMessage(error);
}

const newKey = () => 'admin-' + Date.now() + '-' + Math.random().toString(36).slice(2, 10);
const messageQueue=[];
let activeMessage=null;
function showMessageDialog(options) {
  return new Promise(resolve=>{messageQueue.push({...options,resolve});openNextMessage();});
}
function openNextMessage() {
  if(activeMessage||!messageQueue.length)return;
  activeMessage=messageQueue.shift();
  const {title,message='',mode='notice',value='',multiline=false,confirmText='确定',tone=''}=activeMessage;
  $('messageDialog').dataset.tone=tone;
  $('messageTitle').textContent=title;
  $('messageText').textContent=message;$('messageText').hidden=!message;
  $('messageField').hidden=mode!=='input';
  $('messageInput').hidden=multiline;$('messageTextarea').hidden=!multiline;
  $('messageInput').value='';$('messageTextarea').value='';
  const field=multiline?$('messageTextarea'):$('messageInput');
  if(activeMessage.maxLength)field.maxLength=activeMessage.maxLength;else field.removeAttribute('maxlength');
  field.value=value;
  $('messageLabel').textContent=activeMessage.label||title;$('messageLabel').htmlFor=field.id;
  $('messageError').textContent='';
  $('messageAccept').textContent=confirmText;$('messageCancel').hidden=mode==='notice';
  $('messageDialog').showModal();
  if(mode==='input'){field.focus();field.select();}
  else (mode==='confirm'?$('messageCancel'):$('messageAccept')).focus();
}
function finishMessage(value) {
  if(!activeMessage)return;
  const completed=activeMessage;activeMessage=null;
  $('messageDialog').close();$('messageInput').value='';$('messageTextarea').value='';
  completed.resolve(value);queueMicrotask(openNextMessage);
}
function dismissMessages() {
  messageQueue.splice(0).forEach(message=>message.resolve(null));finishMessage(null);
}
$('messageForm').onsubmit=event=>{
  event.preventDefault();if(!activeMessage)return;
  if(activeMessage.mode==='input'){
    const field=activeMessage.multiline?$('messageTextarea'):$('messageInput'),value=field.value;
    if(activeMessage.required&&!value.trim()){$('messageError').textContent='请填写'+(activeMessage.label||activeMessage.title);field.focus();return;}
    finishMessage(value);
  }else finishMessage(true);
};
$('messageCancel').onclick=()=>finishMessage(null);
$('messageDialog').addEventListener('cancel',event=>{event.preventDefault();finishMessage(null);});
const askConfirmation=(message,options={})=>showMessageDialog({title:'确认操作',message,mode:'confirm',...options});
const askText=(title,value='',options={})=>showMessageDialog({title,value,mode:'input',...options});
// Administrator-facing error text: curated Chinese messages stay actionable, while raw exceptions,
// HTTP status text, database/framework detail, internal codes and English request fields never render.
const SAFE_ERRORS = {
  INVALID_INPUT:'提交内容不符合要求，请修改后重试。',
  VERSION_CONFLICT:'内容已更新，请刷新后重试。',
  PRECONDITION_REQUIRED:'请先读取最新内容再操作。',
  AUTHORIZATION_CHANGED:'权限已变化，请重新登录后再操作。',
  IDEMPOTENCY_KEY_REQUIRED:'操作凭证缺失，请返回后重新提交。',
  FORBIDDEN:'当前账号没有此操作权限。',
  NOT_FOUND:'内容不存在或无权查看。',
  ORGANIZATION_PLAN_REQUIRED:'该操作需要同时调整组织，请到组织调整办理。',
  ID_CARD_TAKEN:'该身份证号已被其他员工使用。',
  PHONE_TAKEN:'该手机号已被使用。',
  OFFBOARDING_SUCCESSOR_REQUIRED:'该员工是单位负责人，请选择继任人。',
  FOUNDER_OFFBOARDING_NOT_ALLOWED:'固定创始人不能办理普通离职。',
  UNFINISHED_HANDOVER_REQUIRED:'仍有未完成任务负责人交接，请先由业务方完成交接和审批。',
  PENDING_SETTLEMENT_REQUIRED:'仍有待审申请或包含离职负责人的审核，请先办结或撤销。',
  BUSINESS_TAKEOVER_REQUIRED:'已发布任务需要先安排业务接管人。',
  PENDING_SETTLEMENT_REQUIRED:'仍有与该员工绑定的待审申请，请先完成交接或由业务方办结。',
  OFFBOARDING_ASSIGNMENT_REQUIRED:'请为每一项未完成任务选择执行交接方式。',
  OFFBOARDING_PENDING_CONFIRMATION:'本人待审申请已变化，请重新读取离职交接并确认将撤销的申请。',
  OFFBOARDING_PENDING_BLOCKED:'仍有他人待审申请涉及离职员工或本次执行交接，请先由业务方办结。',
  OFFBOARDING_PENDING_STALE:'待审申请已变化，请重新读取离职交接后重试。',
  OFFBOARDING_WITHDRAWAL_NOT_ALLOWED:'只能撤销离职员工本人提交的待审申请。',
  ID_CARD_TAKEN:'该身份证号已被其他员工使用。'
};
function safeAdminMessage(error){
  if(!error)return '操作未完成，请稍后重试。';
  if(typeof error==='string')return error;
  const raw=typeof error.message==='string'?error.message.trim():'';
  const technical=error.technical===true||/[A-Za-z]/.test(raw)||/(?:Exception|SQL|jdbc|https?:|stack|undefined|null)/i.test(raw);
  if(raw&&!technical&&raw.length<=200)return raw;
  if(error.code&&SAFE_ERRORS[error.code])return SAFE_ERRORS[error.code];
  if(error.status===401)return '登录已失效，请重新登录。';
  if(error.status===403)return '当前账号没有此操作权限。';
  if(error.status===404)return '内容不存在或无权查看。';
  if(error.status===409)return '数据已变化或存在冲突，请刷新后重试。';
  if(error.status===412)return '内容已更新，请刷新后重试。';
  if(error.status===428)return '请先读取最新内容再操作。';
  if(error.status>=500)return '服务暂时不可用，请稍后重试。';
  if(!error.status)return '网络连接异常，请检查网络后重试。';
  return '操作未完成，请稍后重试。';
}
const fail = (error) => {
  if(!error || error.stale)return;
  if(typeof error==='object'&&((error.epoch!==undefined&&error.epoch!==(state.epoch||0))||(error.originTab&&error.originTab!==state.activeTab)))return;
  return showMessageDialog({title:'操作未完成',message:safeAdminMessage(error),confirmText:'知道了',tone:'error'});
};
const ok = (message) => { clearTimeout(state.okTimer);$('consoleOk').textContent = message || '';if(message)state.okTimer=setTimeout(()=>ok(''),4000); };

/* Same business format as the server: Han characters and ASCII letters only; exactly eleven digits. */
const EMPLOYEE_NAME_PATTERN = /^[\p{Script=Han}A-Za-z]+$/u;
const EMPLOYEE_PHONE_PATTERN = /^[0-9]{11}$/;
function employeeNameFieldError(value) {
  const text = String(value == null ? '' : value).trim();
  if (!text) return '请填写姓名';
  // The business limit counts characters, not UTF-16 units, so supplementary-plane Han
  // characters (two code units in JavaScript) must count as one 字 just like the server.
  if (Array.from(text).length > 100) return '姓名最多100字';
  if (!EMPLOYEE_NAME_PATTERN.test(text)) return '姓名只能包含汉字和英文字母';
  return '';
}
function employeePhoneFieldError(value) {
  const text = String(value == null ? '' : value).trim();
  if (!text) return '请填写登录手机号';
  if (!EMPLOYEE_PHONE_PATTERN.test(text)) return '登录手机号须为11位数字，不能包含区号、空格、字母或分隔符';
  return '';
}
function setFieldFeedback(inputId, errorId, message) {
  const input = $(inputId), box = $(errorId);
  if (input) input.setAttribute('aria-invalid', message ? 'true' : 'false');
  if (box) box.textContent = message || '';
}
function clearEmployeeFieldErrors(prefix) {
  setFieldFeedback(prefix + 'DisplayName', prefix + 'DisplayNameError', '');
  setFieldFeedback(prefix + 'Phone', prefix + 'PhoneError', '');
}

function login() {
  $('loginError').textContent = '';
  const type = $('loginType').value;
  const identifier = $('accountName').value.trim();
  const body = type === 'employee'
    ? { accountType: 'employee', phone: identifier, password: $('password').value, purpose: 'hr' }
    : { accountType: 'admin', accountName: identifier, password: $('password').value };
  fetch('/api/v1/auth/sessions', {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body)
  }).then(async (response) => {
    const payload = await response.json();
    if (!response.ok) { $('loginError').textContent = safeAdminMessage({status:response.status,code:payload.code,message:payload.message,technical:!payload.message}); return; }
    state.epoch=(state.epoch||0)+1;state.planDraft=null;state.token = payload.token;
    state.user = payload.user;
    state.sessionPurpose = payload.sessionPurpose === 'hr' ? 'hr' : 'app';
    localStorage.setItem('pandora.admin.token', payload.token);
    enterConsole();
  });
}

function enterConsole() {
  $('loginSaveStatus').textContent='';
  $('login').hidden = true;
  $('console').hidden = false;
  if (state.sessionPurpose === 'hr') enterHrConsole();
  else if (state.user.accountType === 'admin' && state.user.role === 'admin') enterAdminConsole();
  else { logout(); $('loginError').textContent = '此入口仅供独立管理员或授权人事使用'; }
}

function enterAdminConsole() {
  state.sessionPurpose = 'app';
  state.tabs = state.user.mustChangePassword ? [['account','管理员账号']] : ADMIN_TABS;
  $('who').textContent = (state.user.displayName || '管理员') + '（' + (state.user.role || '') + '）';
  renderTabs();
  $('adminAccountSave').hidden = !!state.user.mustChangePassword;
}

function enterHrConsole() {
  state.sessionPurpose = 'hr';
  state.tabs = state.user.mustChangePassword ? [['hr-account','本人账号']] : HR_TABS;
  $('who').textContent = (state.user.displayName || '人事') + '（人事）';
  $('hrAccountName').textContent = (state.user.displayName || '');
  renderTabs();

}

function renderTabs() {
  const nav = $('tabs');
  nav.innerHTML = '';
  state.tabs.forEach(([id, label], index) => {
    const button = document.createElement('button');
    button.textContent = label;button.dataset.tab=id;
    button.setAttribute('aria-selected', index === 0 ? 'true' : 'false');
    button.onclick = () => selectTab(id, button);
    nav.appendChild(button);
  });
  selectTab(state.tabs[0][0], nav.firstChild);
}

let hrDetailSequence=0,hrDetailInstance=0;
/** A save may refresh only the file instance it was submitted from, not a later reopening. */
function hrDetailIsCurrent(instance,epoch,id) {
  return instance===hrDetailInstance && epoch===(state.epoch||0) && state.hrEmployeeId===id;
}
function selectTab(id, button) {
  const detail = id === 'hr-employee' && state.sessionPurpose === 'hr' && !state.user.mustChangePassword;
  if (!detail && !state.tabs.some(([tab]) => tab === id)) return;
  if (state.activeTab === 'hr-employee' && !detail && state.hrEmployee &&
      ($('hrDuties').value !== (state.hrEmployee.duties || '') ||
       $('tab-hr-employee').querySelector('input[type=file]')?.files.length ||
       [...hrContractFields()].some(el => editedInputs.has(el.id))) &&
      !confirm('档案中有未保存的修改，确认放弃并离开？')) return;
  const generation = ++tabGeneration;
  clearTimeout(employeeLoadTimer);
  clearTimeout(hrLoadTimer);
  employeeLoadSequence++;
  hrLoadSequence++;
  if (state.activeTab === 'crm-import') crmImportView++;
  $('tabRetry').hidden = true;
  $('tabRetry').onclick = () => selectTab(id, button);
  dismissMessages();ok('');state.activeTab=id;
  if(id!=='hr-employee'){
    // Leaving the employee file invalidates pending reads and prevents a late save refresh from
    // reopening a different file or reinitializing a later reopening of the same employee.
    resetContractDraft();
    hrDetailSequence++;hrDetailInstance++;
    state.hrEmployeeId=null;state.hrEmployee=null;state.hrContracts=[];
  }
  if(id!=='offboarding')state.offboarding=null;
  document.querySelectorAll('nav button').forEach((b) => b.setAttribute('aria-selected', 'false'));
  if (button) button.setAttribute('aria-selected', 'true');
  document.querySelectorAll('section').forEach((s) => s.classList.remove('active'));
  $('tab-' + id).classList.add('active');
  $('tabStatus').textContent = detail ? '' : '正在读取…';
  refreshTab(id).catch(fail).finally(() => {
    if (generation === tabGeneration && $('tabRetry').hidden) $('tabStatus').textContent = '';
  });
}

async function refreshTab(id) {
  switch (id) {
    case 'employees':
    case 'organization':
    case 'positions':
    case 'hr-access': {
      const people = id === 'employees' || id === 'organization';
      const [structure, directory] = await Promise.all([
        api('GET', '/api/v1/admin/organization'),
        people ? api('GET', '/api/v1/admin/employees') : null,
      ]);
      state.structure = structure.body;
      if (directory) state.allEmployees = directory.body.items || [];
      renderStructure();
      if (id === 'employees') return loadEmployees();
      if (id === 'hr-access') return loadHrAccess();
      if (id === 'organization') {
        if (!state.planDraft || (!$('planReason').value && JSON.stringify(state.planDraft) === state.planBaseline)) resetPlan();
        else if (state.planVersion !== state.structure.rowVersion) {
          $('planError').textContent = '组织资料已变化，已保留草稿。请核对后重新读取。';
        }
      }
      return;
    }
    case 'company': return renderCompany();
    case 'history': return loadHistory(state.history.offset);
    case 'notifications': return loadNotifications(state.notifications.offset);
    case 'account': return loadAdminAccount();
    case 'crm-import': return crmImportLoad();
    case 'hr-employees': return reloadHrPersonnel();
    case 'hr-expiry': return loadHrExpiry();
    case 'hr-notifications': return loadHrNotifications();
    case 'hr-account':
      if (!state.user.mustChangePassword) {
        const session = (await api('GET', '/api/v1/auth/session')).body;
        $('hrAccountName').textContent = session.displayName;
      }
  }
}

async function reloadAll({reportErrors=true}={}) {
  try {
    state.structure = (await api('GET', '/api/v1/admin/organization')).body;
    state.allEmployees = (await api('GET', '/api/v1/admin/employees')).body.items || [];
    renderStructure();
    if(!await loadEmployees({reportErrors}))return false;
    await renderCompany();
    if (!state.planDraft) resetPlan();
    return true;
  } catch (error) {
    if (error.status === 403 || error.status === 401) exitAdminSession(error);
    else if(reportErrors)fail(error);
    return false;
  }
}

const PLACEMENT_LABELS = {founder:'创始人',department_head:'部门负责人',team_head:'团队负责人',employee:'员工'};

function showEmployeePasswords(entries) {
  const notice=$('employeeSecret');
  notice.innerHTML='<strong>初始密码仅显示一次，请记录并交给员工</strong>'+entries.map(({name,password})=>`<p>${esc(name)}：<span class="secret">${esc(password)}</span></p>`).join('')+
    '<p class="muted">员工使用登录手机号和此密码登录后，须先设置新密码，再重新登录。关闭提示或刷新页面后无法查回。</p><button class="ghost" id="employeeSecretClose">已记录，关闭提示</button>';
  notice.hidden=false;
  $('employeeSecretClose').onclick=()=>{notice.replaceChildren();notice.hidden=true;};
  notice.scrollIntoView({block:'nearest'});
}

const ENTRY_LABELS = {
  request_submitted: '提交申请', request_decided: '审核决定', reviewer_reassigned: '改派审核人',
  route_blocked: '路线阻断', no_reviewer: '无需审核', version_created: '创建版本', version_applied: '版本生效',
  field_change: '字段变更', assignee_order: '负责人顺序', handover: '交接生效', handover_requested: '申请交接',
  reopen: '重开新轮次', completion_returned: '完成退回', offboarding_handover: '离职执行交接',
  deleted: '删除任务'
};
const FIELD_LABELS = {
  title: '标题', description: '说明', acceptanceCriteria: '完成标准', priority: '紧急程度', allDay: '全天',
  startAt: '开始时间', dueAt: '截止时间', startDate: '开始日期', dueDate: '截止日期', assigneeIds: '负责人',
  parentTaskId: '上级任务', tagId: '标签', tagIds: '标签', status: '申请状态', versionId: '版本', executionRound: '执行轮次',
  exemptionReason: '免审原因', reviewerId: '审核人', executionState: '执行状态', progressNote: '当前进展',
  deletedBy: '删除人', deleteReason: '删除原因', deletedAt: '删除时间'
};
const STATE_LABELS = { todo: '待办', doing: '进行中', done: '已完成' };
const REQUEST_LABELS = { pending: '待审核', approved: '已通过', rejected: '已拒绝', withdrawn: '已撤回', direct: '无需审核', expired: '已失效' };
const VERSION_STATUS_LABELS = { proposed: '待审核', applied: '已生效', rejected: '已拒绝', withdrawn: '已撤回', expired: '已失效' };
const KIND_LABELS = { create: '创建', change: '修改', progress: '进展', complete: '完成', reopen: '重开', handover: '交接', reschedule: '排期' };
const PRIORITY_LABELS = { urgent: '紧急', high: '高', medium: '中', low: '低' };
const SOURCE_LABELS = {
  'business-owner': '当前业务责任方', 'original-creator': '原创建人',
  route_refresh: '按当前责任关系刷新', employee_offboarding: '员工离职交接',
  'task-pin': '表单置顶', approval: '审核生效', created: '首次创建'
};
const NO_VALUE = '—';
const UNKNOWN_PERSON = '未知人员';
const UNAVAILABLE_SCHEDULE = '排期不可用';
const UNKNOWN_STRUCTURED_VALUE = '未知字段值';
// The console always renders historical times in the server's authoritative company zone, never the
// browser's local zone. The organization row returned by the admin structure endpoint owns that value;
// the fixed zone is only a defensive fallback before the console has loaded it.
const companyTimeZone = () => {
  const zone = state.structure && state.structure.organization && state.structure.organization.timeZone;
  return zone ? String(zone) : 'Asia/Shanghai';
};
const formatTime = (value, zone) => value
  ? new Date(value).toLocaleString('zh-CN', { hour12: false, timeZone: zone || companyTimeZone() })
  : NO_VALUE;
const formatDate = (value) => {
  if (!value) return NO_VALUE;
  const text = String(value);
  return /^\d{4}-\d{2}-\d{2}/.test(text) ? text.slice(0, 10) : formatTime(value);
};
const stateLabel = (value) => STATE_LABELS[value] || (value ? '未知状态' : NO_VALUE);
const requestLabel = (value) => REQUEST_LABELS[value] || (value ? '未知状态' : NO_VALUE);
const versionStatusLabel = (value) => VERSION_STATUS_LABELS[value] || (value ? '未知状态' : NO_VALUE);
const kindLabel = (value) => KIND_LABELS[value] || (value ? '其他申请' : '申请');
const sourceLabel = (value) => SOURCE_LABELS[value] || (value ? '其他来源' : NO_VALUE);
const entryLabel = (value) => ENTRY_LABELS[value] || (value ? '其他操作' : '操作');
const fieldLabel = (value) => FIELD_LABELS[value] || (value ? '其他字段' : '字段');
const personName = (people, id) => {
  if (!id) return NO_VALUE;
  const known = people && people[id];
  return known || UNKNOWN_PERSON;
};
const peopleNames = (people, csv) => String(csv || '').split(',').filter(Boolean).map((id) => personName(people, id)).join(' → ') || NO_VALUE;
const versionLabel = (versions, id) => {
  if (!id) return NO_VALUE;
  const found = (versions || []).find((version) => version.id === id);
  return found ? 'v' + found.versionNo : '历史版本';
};
const scheduleText = (version, zone) => {
  if (version.allDay) {
    const start = version.startDate ? String(version.startDate).slice(0, 10) : null;
    const due = version.dueDate ? String(version.dueDate).slice(0, 10) : null;
    if (start && due) return start + ' 至 ' + due;
    if (start || due) return (start ? '开始 ' + start : '开始日期不可用') + ' · ' + (due ? '截止 ' + due : '截止日期不可用');
    return '全天' + UNAVAILABLE_SCHEDULE;
  }
  const start = version.startAt ? formatTime(version.startAt, zone) : null;
  const due = version.dueAt ? formatTime(version.dueAt, zone) : null;
  if (start && due) return start + ' — ' + due;
  if (start || due) return (start || '开始时间不可用') + ' — ' + (due || '截止时间不可用');
  return '定时' + UNAVAILABLE_SCHEDULE;
};
// Field names whose before/after content is free business text. Everything else is a structured
// value: a known field is translated, an unrecognized one gets a Chinese placeholder instead of
// echoing a legacy internal code or id.
const FREE_TEXT_FIELDS = new Set(['title', 'description', 'acceptanceCriteria', 'progressNote',
  'deleteReason', 'exemptionReason']);
const structuredValue = (field, raw, people, versions, zone) => {
  if (raw == null || raw === '') return NO_VALUE;
  const text = String(raw);
  if (FREE_TEXT_FIELDS.has(field)) return text;
  if (field === 'assigneeIds') return peopleNames(people, text);
  if (field === 'reviewerId' || field === 'parentTaskId' || field === 'deletedBy') return personName(people, text);
  if (field === 'priority') return PRIORITY_LABELS[text] || '未知紧急程度';
  if (field === 'allDay') return text === 'true' ? '是' : text === 'false' ? '否' : '未知';
  if (field === 'status') return requestLabel(text);
  if (field === 'executionState') return stateLabel(text);
  if (field === 'versionId') return versionLabel(versions, text);
  if (field === 'startAt' || field === 'dueAt' || field === 'deletedAt') return formatTime(text, zone);
  if (field === 'startDate' || field === 'dueDate') return formatDate(text);
  if (field === 'executionRound') return text;
  if (field === 'tagIds' || field === 'tagId') return text;
  return UNKNOWN_STRUCTURED_VALUE;
};

function logout() {
  dismissMessages();ok('');
  tabGeneration++;
  editedInputs.clear();
  state.activeTab = null;
  state.adminAccount = null;
  for (const id of ['adminAccountName','adminDisplayName','companyBody','offWorkTime','planReason','employeeQuery','hrQuery']) $(id).value = '';
  state.employeeRefreshAfterSave=false;
  $('loginSaveStatus').textContent='';
  $('planRefreshRecovery').hidden=true;$('planEditor').hidden=false;
  hrExpiryFilter=undefined;hrExpirySequence++;$('hrExpiryDays').value='';
  if(state.token)fetch('/api/v1/auth/sessions/current',{method:'DELETE',headers:{Authorization:'Bearer '+state.token}}).catch(()=>{});
  state.epoch=(state.epoch||0)+1;hrLoadSequence++;clearTimeout(hrLoadTimer);hrDetailSequence++;hrDetailInstance++;state.token = null; state.user = null;state.sessionPurpose='app';state.planDraft=null;state.structure=null;state.employees=[];state.allEmployees=[];state.employeeTotal=0;state.offboarding=null;state.hrEmployees=[];state.hrEmployeeId=null;state.hrEmployee=null;state.hrContracts=[];state.hrAccess=null;state.history={offset:0,total:0};state.notifications={offset:0,total:0};
  document.querySelectorAll('dialog[open]').forEach(d=>d.close());$('employeeSecret').textContent='';$('employeeSecret').hidden=true;$('scope').textContent='';$('offboardingBody').textContent='';$('historyDetail').textContent='';$('hrRows').innerHTML='';$('hrEmployeeBody').textContent='';$('hrContracts').textContent='';$('hrExpiryRows').innerHTML='';$('hrAccessRows').innerHTML='';$('hrDuties').value='';$('hrAccountError').textContent='';
  resetContractDraft();
  if (typeof resetOnboardingForm === 'function') resetOnboardingForm();
  if (typeof crmImportReset === 'function') crmImportReset();
  localStorage.removeItem('pandora.admin.token');
  $('console').hidden = true; $('login').hidden = false;
  $('password').value = '';
  $('holidayResult').textContent = '';
}

$('loginType').onchange=()=>{const phone=$('loginType').value!=='admin';$('accountName').placeholder=phone?'登录手机号':'管理员账号';$('accountName').autocomplete=phone?'tel':'username';$('loginError').textContent='';};
