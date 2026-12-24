/* Fixed-store PC import for the independent administrator. */
let crmCurrentBatch = null;
let crmWorkbookSheets = [];
let crmImportView = 0;

function crmImportBase() {
  return '/api/v1/admin/crm/imports';
}

async function crmImportRequest(method, suffix = '', body, options = {}) {
  const headers = { Authorization: 'Bearer ' + state.token };
  if (options.key) headers['Idempotency-Key'] = options.key;
  if (options.ifMatch) headers['If-Match'] = options.ifMatch;
  if (!(body instanceof FormData) && body !== undefined) headers['Content-Type'] = 'application/json';
  const epoch = state.epoch || 0;
  const view = crmImportView;
  const response = await fetch(crmImportBase() + suffix, {
    method, headers, body: body instanceof FormData ? body : body === undefined ? undefined : JSON.stringify(body)
  });
  let payload = {};
  try { payload = await response.json(); } catch (ignored) {}
  if (epoch !== (state.epoch || 0) || view !== crmImportView) {
    const error = new Error('账号已切换，请重新读取');
    error.stale = true;
    throw error;
  }
  if (!response.ok) {
    const error = new Error(payload.message || '操作未完成');
    error.status = response.status;
    error.code = payload.code;
    throw error;
  }
  return payload;
}

function crmImportError(error) {
  if (error && error.stale) return;
  $('crmImportError').textContent = safeAdminMessage(error);
}

function crmImportSetSheets(sheets) {
  const select = $('crmImportSheet');
  select.replaceChildren(new Option('自动识别商城订单表', ''));
  let preferred = '';
  for (const sheet of sheets) {
    select.add(new Option(sheet.name, sheet.name));
    const headers = sheet.headers || [];
    if (!preferred && headers.includes('用户名称') && headers.includes('订单编号')) preferred = sheet.name;
  }
  select.value = preferred;
}

function crmImportReset() {
  crmImportView++;
  crmCurrentBatch = null;
  crmWorkbookSheets = [];
  if (!document.getElementById('crmImportFile')) return;
  $('crmImportFile').value = '';
  $('crmImportError').textContent = '';
  $('crmImportResult').replaceChildren();
  crmImportSetSheets([]);
  $('crmImportBatches').replaceChildren();
  $('crmImportConfirm').disabled = true;
}

function crmImportTime(value) {
  if (!value) return '';
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return String(value);
  return new Intl.DateTimeFormat('zh-CN', {
    year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit',
    hour12: false, timeZone: companyTimeZone()
  }).format(date);
}

async function crmImportLoad() {
  crmImportView++;
  $('crmImportError').textContent = '';
  try {
    const generation = tabGeneration;
    const batches = await crmImportRequest('GET', '?limit=10');
    if (generation !== tabGeneration) return;
    const box = $('crmImportBatches');
    box.replaceChildren();
    const items = batches.items || [];
    if (!items.length) {
      const empty = document.createElement('p');
      empty.className = 'muted';
      empty.textContent = '暂无导入批次';
      box.append(empty);
      return;
    }
    for (const batch of items) {
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'ghost';
      const totals = batch.totals || {};
      button.textContent = [
        batch.sourceName || '商城', batch.fileName || '文件', crmImportStatus(batch.status),
        `客户 ${totals.customers ?? 0}`, `订单 ${totals.details ?? 0}`,
        `操作人 ${batch.creatorName || '—'}`, crmImportTime(batch.createdAt)
      ].filter(Boolean).join(' · ');
      button.setAttribute('aria-label', '查看批次：' + (batch.fileName || ''));
      button.onclick = async () => {
        $('crmImportError').textContent = '';
        try {
          crmCurrentBatch = await crmImportRequest('GET', '/' + encodeURIComponent(batch.id));
          crmImportRender();
        } catch (error) { crmImportError(error); }
      };
      box.append(button);
    }
  } catch (error) {
    if (!error.stale && state.activeTab === 'crm-import') tabFailure();
    crmImportError(error);
  }
}

async function crmImportInspect() {
  crmImportView++;
  $('crmImportError').textContent = '';
  const file = $('crmImportFile').files[0];
  if (!file) { $('crmImportError').textContent = '请选择商城 Excel 文件'; return; }
  const form = new FormData();
  form.append('file', file);
  try {
    const result = await crmImportRequest('POST', '/workbook', form);
    crmWorkbookSheets = result.sheets || [];
    crmImportSetSheets(crmWorkbookSheets);
  } catch (error) { crmImportError(error); }
}

async function crmImportPreview() {
  crmImportView++;
  $('crmImportError').textContent = '';
  const file = $('crmImportFile').files[0];
  if (!file) { $('crmImportError').textContent = '请选择商城 Excel 文件'; return; }
  const form = new FormData();
  form.append('file', file);
  if ($('crmImportSheet').value) form.append('sheet', $('crmImportSheet').value);
  try {
    crmCurrentBatch = await crmImportRequest('POST', '', form, { key: newKey() });
    crmImportRender();
    await crmImportLoad();
  } catch (error) { crmImportError(error); }
}

const crmImportStatus = value => ({preview:'待确认', confirmed:'已确认', failed:'无法预览', discarded:'已作废',
  new:'新增', updated:'更新', update:'更新', unchanged:'无变化', conflict:'待处理',
  error:'错误', restore:'待恢复', restored:'已恢复'})[value] || '待处理';
const crmImportKind = value => value === 'company' ? '企业' : '个人';
const crmImportCandidates = issue =>
  (issue.details || []).filter(item => item && typeof item === 'object' && item.id);

function crmImportValue(value) {
  return value === null || value === undefined || value === '' ? '未设置' : String(value);
}

function crmImportLabels(batch) {
  const labels = {};
  for (const field of batch.mapping?.fields || []) labels[field.key] = field.label || field.header || '资料';
  return labels;
}

function crmImportIssueText(issue) {
  const place = issue.rowNo ? `第 ${issue.rowNo} 行` : (issue.cell ? `单元格 ${issue.cell}` : '');
  return (place ? place + '：' : '') + (issue.message || '需要处理');
}

function crmImportWarningText(warning) {
  if (warning.message) return (warning.rowNo ? `第 ${warning.rowNo} 行：` : '') + warning.message;
  const label = warning.header || '字段';
  if (warning.code === 'IDENTIFIER_NUMERIC')
    return `第 ${warning.rowNo} 行「${label}」：数字可能丢失前导零，请核对`;
  if (warning.code === 'IDENTIFIER_PRECISION_LOST')
    return `第 ${warning.rowNo} 行「${label}」：科学计数法可能丢失精度，请核对`;
  return `第 ${warning.rowNo || ''} 行「${label}」：请核对`;
}

function crmImportChangeText(change, labels) {
  const label = labels[change.field] || change.label || '资料';
  return `${label}：${crmImportValue(change.before)} → ${crmImportValue(change.after)}`;
}

function crmImportAddChanges(card, changes, labels) {
  for (const change of changes || []) {
    const line = document.createElement('p');
    line.textContent = crmImportChangeText(change, labels);
    card.append(line);
  }
}

function crmImportRenderError(error, box) {
  if (!error) return;
  const card = document.createElement('div');
  card.className = 'card';
  const heading = document.createElement('h3');
  heading.textContent = error.message || '无法预览';
  card.append(heading);
  for (const issue of error.issues || []) {
    const line = document.createElement('p');
    line.className = 'error';
    line.textContent = crmImportIssueText(issue);
    card.append(line);
  }
  box.append(card);
}

function crmImportCustomerCard(customer, labels) {
  const card = document.createElement('div');
  card.className = 'card';
  const heading = document.createElement('h3');
  heading.textContent = `${customer.userName || '未命名客户'} · ${crmImportStatus(customer.action)} · 原行 ${(customer.rows || []).join('、') || '—'}`;
  card.append(heading);

  const summaryChanges = customer.summary?.changes || [];
  if (summaryChanges.length) {
    const title = document.createElement('h4');
    title.textContent = '会员及累计';
    card.append(title);
    crmImportAddChanges(card, summaryChanges, labels);
  }

  for (const detail of customer.details || []) {
    const block = document.createElement('div');
    block.className = 'card';
    const title = document.createElement('h4');
    title.textContent = `订单 ${detail.detailKey || ''} · ${crmImportStatus(detail.action)} · 原行 ${(detail.rows || []).join('、') || '—'}`;
    block.append(title);
    const changes = detail.changes || [];
    if (changes.length) crmImportAddChanges(block, changes, labels);
    else if (detail.action === 'new' || detail.action === 'updated' || detail.action === 'restore') {
      const after = detail.after || {};
      for (const [key, value] of Object.entries(after)) {
        const line = document.createElement('p');
        line.textContent = `${labels[key] || '资料'}：${crmImportValue(value)}`;
        block.append(line);
      }
    }
    card.append(block);
  }

  for (const issue of customer.issues || []) {
    const candidates = crmImportCandidates(issue);
    if (!candidates.length) {
      const line = document.createElement('p');
      line.className = 'error';
      line.textContent = crmImportIssueText(issue);
      card.append(line);
      continue;
    }
    const description = document.createElement('p');
    description.className = 'error';
    description.id = 'crm-import-match-' + issue.rowNo;
    description.textContent = `第 ${issue.rowNo} 行：${issue.message}`;
    const select = document.createElement('select');
    select.setAttribute('aria-label', customer.userName + '的匹配客户');
    select.setAttribute('aria-describedby', description.id);
    select.add(new Option('请选择匹配客户', ''));
    for (const candidate of candidates) {
      select.add(new Option(`${candidate.name} · ${crmImportKind(candidate.kind)} · ${candidate.phone || candidate.email || '无联系方式'}`, candidate.id));
    }
    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'ghost';
    button.textContent = '确认匹配';
    button.onclick = () => crmImportResolve(issue.rowNo, select.value);
    card.append(description, select, button);
  }

  if (customer.newCustomer) {
    const kind = document.createElement('select');
    kind.setAttribute('aria-label', customer.userName + '的客户类型');
    kind.add(new Option('个人', 'personal'));
    kind.add(new Option('企业', 'company'));
    kind.value = customer.kind || 'personal';
    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'ghost';
    button.textContent = '确认客户类型';
    button.onclick = () => crmImportResolve((customer.rows || [])[0], null, kind.value);
    card.append(kind, button);
  }
  return card;
}

function crmImportRender() {
  const batch = crmCurrentBatch;
  const box = $('crmImportResult');
  box.replaceChildren();
  $('crmImportConfirm').disabled = !batch || batch.status !== 'preview' || batch.preview?.confirmable !== true;
  if (!batch) return;

  const labels = crmImportLabels(batch);
  const card = document.createElement('div');
  card.className = 'card';
  const heading = document.createElement('h3');
  heading.textContent = `${batch.sourceName || '商城'} · ${batch.fileName || '商城 Excel'} · ${crmImportStatus(batch.status)}`;
  card.append(heading);
  const meta = document.createElement('p');
  meta.className = 'muted';
  meta.textContent = [
    batch.sheet ? `工作表：${batch.sheet}` : '',
    batch.creatorName ? `操作人：${batch.creatorName}` : '',
    batch.createdAt ? `时间：${crmImportTime(batch.createdAt)}` : ''
  ].filter(Boolean).join(' · ');
  card.append(meta);
  if (batch.status === 'preview' && batch.expiresAt) {
    const expiry = document.createElement('p');
    expiry.className = 'muted';
    expiry.textContent = `确认截止：${crmImportTime(batch.expiresAt)}`;
    card.append(expiry);
  }
  box.append(card);

  crmImportRenderError(batch.error, box);

  const preview = batch.preview || {};
  const totals = preview.totals || batch.result?.totals || {};
  if (preview.totals) {
    const overview = document.createElement('p');
    overview.textContent = [
      `客户 ${totals.customers ?? 0}`, `新增 ${totals.newCustomers ?? 0}`,
      `更新 ${totals.updatedCustomers ?? 0}`, `无变化 ${totals.unchangedCustomers ?? 0}`,
      `待处理 ${totals.conflictCustomers ?? 0}`, `订单 ${totals.details ?? 0}`
    ].join(' · ');
    box.append(overview);
  }

  const warnings = preview.warnings || [];
  if (warnings.length) {
    const details = document.createElement('details');
    const summary = document.createElement('summary');
    summary.textContent = `提示（${warnings.length}）`;
    details.append(summary);
    for (const warning of warnings) {
      const line = document.createElement('p');
      line.className = 'muted';
      line.textContent = crmImportWarningText(warning);
      details.append(line);
    }
    box.append(details);
  }

  for (const customer of preview.customers || []) box.append(crmImportCustomerCard(customer, labels));

  if ((batch.rows || []).length) {
    const heading = document.createElement('h3');
    heading.textContent = '逐行状态';
    box.append(heading);
    for (const row of batch.rows) {
      const line = document.createElement('p');
      line.textContent = `第 ${row.rowNo} 行${row.customerName ? ' · ' + row.customerName : ''} · ${crmImportStatus(row.status)}${row.message ? ' · ' + row.message : ''}`;
      box.append(line);
    }
  }

  if (batch.result) {
    const done = document.createElement('p');
    done.className = 'ok';
    const resultTotals = batch.result.totals || {};
    done.textContent = [
      '导入完成', batch.confirmerName ? `确认人 ${batch.confirmerName}` : '',
      `新增客户 ${resultTotals.createdCustomers ?? 0}`, `更新客户 ${resultTotals.updatedCustomers ?? 0}`,
      `新增订单 ${resultTotals.createdDetails ?? 0}`, `更新订单 ${resultTotals.updatedDetails ?? 0}`
    ].filter(Boolean).join(' · ');
    box.append(done);
  }
}

async function crmImportResolve(rowNo, customerId, newCustomerKind) {
  crmImportView++;
  if (!rowNo || (!customerId && !newCustomerKind)) {
    $('crmImportError').textContent = '请选择匹配客户或客户类型';
    return;
  }
  $('crmImportError').textContent = '';
  try {
    const resolution = { rowNo };
    if (customerId) resolution.customerId = customerId;
    if (newCustomerKind) resolution.newCustomerKind = newCustomerKind;
    crmCurrentBatch = await crmImportRequest('PUT', '/' + encodeURIComponent(crmCurrentBatch.id) + '/resolutions',
      { resolutions: [resolution] }, { key: newKey(), ifMatch: '"' + crmCurrentBatch.rowVersion + '"' });
    crmImportRender();
  } catch (error) { crmImportError(error); }
}

async function crmImportConfirm() {
  crmImportView++;
  if (!crmCurrentBatch) return;
  $('crmImportError').textContent = '';
  try {
    crmCurrentBatch = await crmImportRequest('POST', '/' + encodeURIComponent(crmCurrentBatch.id) + '/confirm',
      undefined, { key: newKey(), ifMatch: '"' + crmCurrentBatch.rowVersion + '"' });
    crmImportRender();
    await crmImportLoad();
  } catch (error) { crmImportError(error); }
}

$('crmImportInspect').onclick = crmImportInspect;
$('crmImportFile').onchange = () => {
  crmImportView++;
  crmCurrentBatch = null;
  crmImportRender();
  $('crmImportError').textContent = '';
  crmImportSetSheets([]);
  crmImportInspect();
};
$('crmImportSheet').onchange = () => {
  crmImportView++;
  crmCurrentBatch = null;
  crmImportRender();
};
$('crmImportPreview').onclick = crmImportPreview;
$('crmImportConfirm').onclick = crmImportConfirm;
