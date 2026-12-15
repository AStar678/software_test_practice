/* Shared PC import view for the independent administrator and the fixed founder. */
let crmCurrentBatch = null;
let crmWorkbookSheets = [];

function crmImportBase() {
  return state.user && state.user.accountType === 'admin'
    ? '/api/v1/admin/crm/imports' : '/api/v1/crm/pc-imports';
}

async function crmImportRequest(method, suffix = '', body, options = {}) {
  const headers = { Authorization: 'Bearer ' + state.token };
  if (options.key) headers['Idempotency-Key'] = options.key;
  if (options.ifMatch) headers['If-Match'] = options.ifMatch;
  if (!(body instanceof FormData) && body !== undefined) headers['Content-Type'] = 'application/json';
  const epoch = state.epoch || 0;
  const response = await fetch(crmImportBase() + suffix, {
    method, headers, body: body instanceof FormData ? body : body === undefined ? undefined : JSON.stringify(body)
  });
  const payload = await response.json();
  if (epoch !== (state.epoch || 0)) throw new Error('账号已切换，请重新读取');
  if (!response.ok) {
    const error = new Error(payload.message || '操作未完成');
    error.status = response.status;
    error.code = payload.code;
    throw error;
  }
  return payload;
}

function crmImportError(error) {
  $('crmImportError').textContent = safeAdminMessage(error);
}

function crmImportOptions(select, values, emptyLabel) {
  select.replaceChildren();
  if (emptyLabel) select.add(new Option(emptyLabel, ''));
  for (const value of values) select.add(new Option(value.label, value.value));
}

async function crmImportLoad() {
  $('crmImportError').textContent = '';
  try {
    const [sources, batches] = await Promise.all([
      crmImportRequest('GET', '/sources'), crmImportRequest('GET', '?limit=10')
    ]);
    const priorSource = $('crmImportSource').value || crmCurrentBatch?.sourceKey || '';
    crmImportOptions($('crmImportSource'), (sources.items || []).map(row => ({
      label: row.name, value: row.sourceKey
    })), '新建来源');
    if ([...$('crmImportSource').options].some(option => option.value === priorSource))
      $('crmImportSource').value = priorSource;
    const box = $('crmImportBatches');
    box.replaceChildren();
    for (const batch of batches.items || []) {
      const button = document.createElement('button');
      button.type = 'button'; button.className = 'ghost';
      button.textContent = `${batch.sourceName || '来源'} · ${batch.fileName || '文件'} · ${crmImportStatus(batch.status)}`;
      button.onclick = async () => {
        try { crmCurrentBatch = await crmImportRequest('GET', '/' + encodeURIComponent(batch.id)); crmImportRender(); }
        catch (error) { crmImportError(error); }
      };
      box.append(button);
    }
  } catch (error) { crmImportError(error); }
}

function crmImportHeaders() {
  const sheet = crmWorkbookSheets.find(item => item.name === $('crmImportSheet').value);
  const headers = sheet?.headers || [];
  crmImportOptions($('crmImportName'), headers.map(h => ({label: h, value: h})), null);
  crmImportOptions($('crmImportRecord'), headers.map(h => ({label: h, value: h})), '不选择');
  const box = $('crmImportLabels');
  box.replaceChildren();
  if (headers.length) {
    const heading = document.createElement('h3'); heading.textContent = '字段展示标签'; box.append(heading);
  }
  for (const header of headers) {
    const line = document.createElement('div'); line.className = 'row';
    const label = document.createElement('label'); label.textContent = header;
    const input = document.createElement('input'); input.dataset.header = header;
    input.maxLength = 120; input.value = /\p{Script=Han}/u.test(header) ? header : '';
    input.placeholder = '中文展示标签'; input.setAttribute('aria-label', header + '的中文展示标签');
    line.append(label, input); box.append(line);
  }
  if (headers.includes('用户名称')) $('crmImportName').value = '用户名称';
  else if (headers.includes('客户名称')) $('crmImportName').value = '客户名称';
  if (headers.includes('订单编号')) $('crmImportRecord').value = '订单编号';
}

async function crmImportInspect() {
  $('crmImportError').textContent = '';
  const file = $('crmImportFile').files[0];
  if (!file) { $('crmImportError').textContent = '请选择 Excel 文件'; return; }
  const form = new FormData(); form.append('file', file);
  try {
    const result = await crmImportRequest('POST', '/workbook', form);
    crmWorkbookSheets = result.sheets || [];
    crmImportOptions($('crmImportSheet'), crmWorkbookSheets.map(sheet => ({label: sheet.name, value: sheet.name})), null);
    crmImportHeaders();
  } catch (error) { crmImportError(error); }
}

async function crmImportPreview() {
  $('crmImportError').textContent = '';
  const file = $('crmImportFile').files[0];
  if (!file || !$('crmImportSheet').value || !$('crmImportName').value) {
    $('crmImportError').textContent = '请选择文件、工作表和客户名称列'; return;
  }
  if (!$('crmImportSource').value && !$('crmImportSourceName').value.trim()) {
    $('crmImportError').textContent = '请选择来源或填写新来源名称'; return;
  }
  const labels = {};
  for (const input of $('crmImportLabels').querySelectorAll('input[data-header]')) {
    if (input.value.trim()) labels[input.dataset.header] = input.value.trim();
  }
  const form = new FormData();
  form.append('file', file);
  form.append('sheet', $('crmImportSheet').value);
  form.append('nameColumn', $('crmImportName').value);
  if ($('crmImportRecord').value) form.append('recordColumn', $('crmImportRecord').value);
  if ($('crmImportSource').value) form.append('sourceKey', $('crmImportSource').value);
  else form.append('sourceName', $('crmImportSourceName').value.trim());
  form.append('labels', JSON.stringify(labels));
  try {
    crmCurrentBatch = await crmImportRequest('POST', '', form, {key: newKey()});
    crmImportRender();
    await crmImportLoad();
  } catch (error) { crmImportError(error); }
}

const crmImportStatus = value => ({preview:'待确认', confirmed:'已确认', failed:'无法预览',
  new:'新增', updated:'更新', update:'更新', unchanged:'无变化', conflict:'待处理',
  error:'错误', restore:'待恢复', restored:'已恢复'})[value] || '待处理';
const crmImportKind = value => value === 'company' ? '企业' : '个人';
const crmImportCandidates = issue =>
  (issue.details || []).filter(item => item && typeof item === 'object' && item.id);

function crmImportRender() {
  const batch = crmCurrentBatch;
  const box = $('crmImportResult'); box.replaceChildren();
  $('crmImportConfirm').disabled = !batch || batch.status !== 'preview' || batch.preview?.confirmable !== true;
  if (!batch) return;
  const heading = document.createElement('p');
  heading.textContent = `${batch.sourceName || '来源'} · ${crmImportStatus(batch.status)} · ${batch.creatorName || ''}`;
  box.append(heading);
  const preview = batch.preview || {};
  const labels = Object.fromEntries((batch.mapping?.fields || []).map(field => [field.key, field.label]));
  const totals = preview.totals || batch.result?.totals || {};
  const overview = document.createElement('p');
  overview.textContent = `客户 ${totals.customers ?? 0} · 新增 ${totals.createdCustomers ?? totals.newCustomers ?? 0} · 更新 ${totals.updatedCustomers ?? 0} · 明细 ${totals.details ?? 0}`;
  box.append(overview);
  for (const issue of [...(preview.rowIssues || []), ...(preview.issues || [])]) {
    if (crmImportCandidates(issue).length) continue;
    const line = document.createElement('p'); line.className = 'error';
    line.textContent = `第 ${issue.rowNo || (issue.rows || []).join('、')} 行：${issue.message || '需要处理'}`;
    box.append(line);
  }
  for (const row of batch.rows || []) {
    const line = document.createElement('p');
    line.textContent = `第 ${row.rowNo} 行 · ${crmImportStatus(row.status)}${row.message ? ' · ' + row.message : ''}`;
    box.append(line);
  }
  for (const customer of preview.customers || []) {
    const card = document.createElement('div'); card.className = 'card';
    const title = document.createElement('h3');
    title.textContent = `${customer.userName} · ${crmImportStatus(customer.action)} · 原行 ${(customer.rows || []).join('、')}`;
    card.append(title);
    for (const detail of customer.details || []) {
      const line = document.createElement('p');
      const values = Object.entries(detail.after || {}).map(([key, value]) => `${labels[key] || '资料'}：${value}`).join(' · ');
      line.textContent = `${crmImportStatus(detail.action)} ${values}`;
      card.append(line);
    }
    for (const issue of customer.issues || []) {
      const candidates = crmImportCandidates(issue);
      if (!candidates.length) continue;
      const description = document.createElement('p');
      description.id = `crm-import-match-${issue.rowNo}`;
      description.className = 'error';
      description.textContent = `第 ${issue.rowNo} 行：${issue.message}`;
      const select = document.createElement('select');
      select.setAttribute('aria-label', customer.userName + '的匹配客户');
      select.setAttribute('aria-describedby', description.id);
      select.add(new Option('请选择匹配客户', ''));
      for (const candidate of candidates) {
        select.add(new Option(`${candidate.name} · ${crmImportKind(candidate.kind)} · ${candidate.phone || candidate.email || '无联系方式'}`, candidate.id));
      }
      const button = document.createElement('button'); button.type = 'button'; button.textContent = '确认匹配';
      button.onclick = () => crmImportResolve(issue.rowNo, select.value);
      card.append(description, select, button);
    }
    if (customer.newCustomer) {
      const kind = document.createElement('select');
      kind.setAttribute('aria-label', customer.userName + '的客户类型');
      kind.add(new Option('个人', 'personal')); kind.add(new Option('企业', 'company'));
      kind.value = customer.kind || 'personal';
      const button = document.createElement('button'); button.type = 'button'; button.textContent = '确认客户类型';
      button.onclick = () => crmImportResolve((customer.rows || [])[0], null, kind.value);
      card.append(kind, button);
    }
    box.append(card);
  }
  if (batch.result) {
    const done = document.createElement('p');
    done.textContent = `导入完成 · 操作人 ${batch.confirmerName || '当前账号'} · 新增客户 ${batch.result.totals?.createdCustomers || 0} · 新增记录 ${batch.result.totals?.createdDetails || 0}`;
    box.append(done);
  }
}

async function crmImportResolve(rowNo, customerId, newCustomerKind) {
  if (!rowNo || (!customerId && !newCustomerKind)) { $('crmImportError').textContent = '请选择匹配客户或客户类型'; return; }
  try {
    const resolution = {rowNo};
    if (customerId) resolution.customerId = customerId;
    if (newCustomerKind) resolution.newCustomerKind = newCustomerKind;
    crmCurrentBatch = await crmImportRequest('PUT', '/' + encodeURIComponent(crmCurrentBatch.id) + '/resolutions',
      {resolutions:[resolution]}, {key:newKey(), ifMatch:'"' + crmCurrentBatch.rowVersion + '"'});
    crmImportRender();
  } catch (error) { crmImportError(error); }
}

async function crmImportConfirm() {
  if (!crmCurrentBatch) return;
  try {
    crmCurrentBatch = await crmImportRequest('POST', '/' + encodeURIComponent(crmCurrentBatch.id) + '/confirm',
      undefined, {key:newKey(), ifMatch:'"' + crmCurrentBatch.rowVersion + '"'});
    crmImportRender(); await crmImportLoad();
  } catch (error) { crmImportError(error); }
}

$('crmImportInspect').onclick = crmImportInspect;
$('crmImportSheet').onchange = crmImportHeaders;
$('crmImportPreview').onclick = crmImportPreview;
$('crmImportConfirm').onclick = crmImportConfirm;
