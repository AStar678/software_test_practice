/* Company, task history and notifications */
async function renderCompany() {
  const company = (await api('GET', '/api/v1/admin/company')).body;
  $('offWorkTime').value = (company.offWorkTime || '18:00:00').slice(0, 5);
  $('companyLimit').textContent = `当前 ${company.items.length} / ${company.limit} 条。`;
  $('companyRows').innerHTML = company.items.map((item, index) => `<tr>
    <td>${index + 1}</td><td>${item.body}</td>
    <td><button class="ghost" data-company-up="${item.id}" ${index === 0 ? 'disabled' : ''}>上移</button>
        <button class="ghost" data-company-edit="${item.id}" data-version="${item.rowVersion}" data-body="${item.body}">编辑</button>
        <button class="ghost" data-company-delete="${item.id}" data-version="${item.rowVersion}">删除</button></td></tr>`).join('');
  document.querySelectorAll('[data-company-up]').forEach((button) => button.onclick = () => reorder(button.dataset.companyUp));
  document.querySelectorAll('[data-company-edit]').forEach((button) => button.onclick = async () => {
    const body = await askText('编辑公司信息', button.dataset.body,{label:'正文',multiline:true});
    if (body === null) return;
    try { await api('PATCH', '/api/v1/admin/company/items/' + button.dataset.companyEdit, { body }, { key: newKey(), ifMatch: '"' + button.dataset.version + '"' }); ok('已保存'); renderCompany(); }
    catch (error) { fail(error); }
  });
  document.querySelectorAll('[data-company-delete]').forEach((button) => button.onclick = async () => {
    if (!await askConfirmation('删除该条公司信息？',{title:'删除公司信息',confirmText:'删除'})) return;
    try { await api('DELETE', '/api/v1/admin/company/items/' + button.dataset.companyDelete, undefined, { key: newKey(), ifMatch: '"' + button.dataset.version + '"' }); ok('已删除'); renderCompany(); }
    catch (error) { fail(error); }
  });
}

async function reorder(moveUpId) {
  const company = (await api('GET', '/api/v1/admin/company')).body;
  const ids = company.items.map((i) => i.id);
  const index = ids.indexOf(moveUpId);
  if (index <= 0) return;
  [ids[index - 1], ids[index]] = [ids[index], ids[index - 1]];
  try { await api('POST', '/api/v1/admin/company/items/reorder', { orderedIds: ids }, { key: newKey() }); ok('顺序已保存'); renderCompany(); }
  catch (error) { fail(error); }
}

function historySearchParams(offset) {
  const params = new URLSearchParams();
  params.set('limit', '20');
  params.set('offset', String(offset));
  const query = $('historyQuery').value.trim();
  if (query) params.set('q', query);
  if ($('historyState').value) params.set('state', $('historyState').value);
  if ($('historyRequest').value) params.set('requestStatus', $('historyRequest').value);
  if ($('historyDeleted').value) params.set('deleted', $('historyDeleted').value);
  return params.toString();
}

async function loadHistory(offset) {
  state.history.offset = offset;
  try {
    const result = (await api('GET', '/api/v1/admin/tasks?' + historySearchParams(offset))).body;
    state.history.total = result.total || 0;
    $('historyHint').textContent = `共 ${result.total || 0} 条任务，按创建时间倒序。当前显示第 ${result.items.length ? offset + 1 : 0}—${offset + result.items.length} 条。`;
    $('historyRows').innerHTML = result.items.map((task) => `<tr>
      <td>${esc(task.title || '（尚未发布）')}<div class="muted">${esc(task.taskId)}</div></td>
      <td>${esc(STATE_LABELS[task.executionState] || (task.published ? task.executionState : '未发布'))}</td>
      <td>${esc((task.ownerNames || []).join(' → ') || '—')}</td>
      <td>${esc(task.creatorName || task.creatorId || '—')}</td>
      <td>${esc(formatTime(task.createdAt))}</td>
      <td>${esc(REQUEST_LABELS[task.latestRequestStatus] || task.latestRequestStatus || '—')}${task.pendingKind ? '<div class="muted">' + esc(KIND_LABELS[task.pendingKind] || task.pendingKind) + '待审</div>' : ''}</td>
      <td>${task.deleted ? '<strong>已删除</strong><div class="muted">' + esc(formatTime(task.deletedAt)) + ' · ' + esc(task.deletedByName || task.deletedBy || '—') + '</div>' : '正常'}</td>
      <td><button class="ghost" data-history-task="${esc(task.taskId)}">查看历史</button></td></tr>`).join('')
      || '<tr><td colspan="8">没有符合条件的任务。</td></tr>';
    document.querySelectorAll('[data-history-task]').forEach((button) => button.onclick = () => openTaskHistory(button.dataset.historyTask));
    const pages = Math.ceil((result.total || 0) / 20) || 1;
    const page = Math.floor(offset / 20) + 1;
    $('historyPager').innerHTML = `<button class="ghost" id="historyPrev" ${offset <= 0 ? 'disabled' : ''}>上一页</button>
      <span class="muted">第 ${page} / ${pages} 页</span>
      <button class="ghost" id="historyNext" ${result.nextOffset == null ? 'disabled' : ''}>下一页</button>`;
    $('historyPrev').onclick = () => loadHistory(Math.max(0, offset - 20));
    $('historyNext').onclick = () => { if (result.nextOffset != null) loadHistory(result.nextOffset); };
  } catch (error) { fail(error); }
}

function entryDetailText(entry, people, versions) {
  const detail = entry.detail || {};
  switch (entry.entryType) {
    case 'request_decided':
      return `${kindLabel(detail.kind)} · ${requestLabel(detail.status)}${detail.comment ? ' · 决定意见：' + detail.comment : ''}${detail.source ? ' · 来源：' + sourceLabel(detail.source) : ''}`;
    case 'no_reviewer':
      return entry.afterValue || detail.reason || detail.exemptionReason || '免审原因已记录';
    case 'reviewer_reassigned':
      return `${personName(people, entry.beforeValue)} → ${personName(people, entry.afterValue)}${detail.reason ? ' · ' + detail.reason : ''}${detail.source ? ' · 来源：' + sourceLabel(detail.source) : ''}`;
    case 'route_blocked':
      return detail.reason || '当前直属关系不可用，等待管理员修复';
    case 'handover':
    case 'handover_requested':
      return `${personName(people, detail.sourceUserId)} → ${personName(people, detail.targetUserId)}`;
    case 'offboarding_handover':
      return `离职交接：${peopleNames(people, (detail.replacedEmployeeIds || []).join(','))} → ${peopleNames(people, (detail.addedEmployeeIds || []).join(','))}${detail.reason ? ' · 原因：' + detail.reason : ''}`;
    case 'reopen':
      return `第 ${entry.beforeValue || '—'} 轮 → 第 ${entry.afterValue || '—'} 轮${detail.reason ? ' · 原因：' + detail.reason : ''}`;
    case 'completion_returned':
      return detail.comment || '完成申请被退回，恢复进行中';
    case 'version_applied':
      return `${kindLabel(detail.kind)}生效${detail.executionState ? ' · ' + stateLabel(detail.executionState) : ''}`;
    case 'version_created':
      return detail.versionId ? '创建 ' + versionLabel(versions, detail.versionId) : '创建首个版本';
    case 'deleted':
      return `来源：${sourceLabel(detail.source)}${detail.reason ? ' · 原因：' + detail.reason : ''}`;
    default:
      return '';
  }
}

function entryValues(entry, people, versions, zone) {
  const detail = entry.detail || {};
  if (entry.entryType === 'assignee_order') {
    return {
      before: (detail.beforeOrder || []).map((id) => personName(people, id)).join(' → ') || NO_VALUE,
      after: (detail.afterOrder || []).map((id) => personName(people, id)).join(' → ') || NO_VALUE
    };
  }
  if (entry.entryType === 'handover' || entry.entryType === 'handover_requested') {
    return { before: personName(people, detail.sourceUserId), after: personName(people, detail.targetUserId) };
  }
  if (entry.entryType === 'request_submitted') {
    return { before: NO_VALUE, after: `${kindLabel(detail.kind)} · ${requestLabel(detail.status)}` };
  }
  if (entry.entryType === 'no_reviewer' || entry.entryType === 'route_blocked') {
    return { before: '需要审核', after: entry.afterValue || detail.reason || '免审' };
  }
  if (entry.entryType === 'request_decided') {
    return { before: '待审核', after: requestLabel(entry.afterValue) };
  }
  if (entry.entryType === 'reviewer_reassigned') {
    return { before: personName(people, entry.beforeValue), after: personName(people, entry.afterValue) };
  }
  if (entry.entryType === 'version_created') {
    return { before: NO_VALUE, after: versionLabel(versions, detail.versionId) };
  }
  return {
    before: structuredValue(entry.fieldName, entry.beforeValue, people, versions, zone),
    after: structuredValue(entry.fieldName, entry.afterValue, people, versions, zone)
  };
}

async function openTaskHistory(taskId) {
  try {
    const history = (await api('GET', '/api/v1/admin/tasks/' + encodeURIComponent(taskId) + '/history')).body;
    const people = history.people || {};
    const zone = companyTimeZone();
    const exemptions = (history.entries || []).filter((entry) => entry.entryType === 'no_reviewer').map((entry) => entry.afterValue).filter(Boolean);
    const versions = (history.versions || []).map((version) => `<tr>
      <td>v${esc(version.versionNo)}</td><td>${esc(versionStatusLabel(version.status))}</td><td>${esc(version.title || NO_VALUE)}</td>
      <td>${esc((version.assigneeIds || []).map((id) => personName(people, id)).join(' → ') || NO_VALUE)}</td>
      <td>${esc(scheduleText(version, zone))}</td>
      <td>${esc(personName(people, version.createdBy))}</td>
      <td>${esc(stateLabel(version.executionState))}</td><td>${esc(formatTime(version.createdAt))}</td></tr>`).join('');
    const entries = (history.entries || []).map((entry) => {
      const values = entryValues(entry, people, history.versions, zone);
      const note = entryDetailText(entry, people, history.versions);
      return `<tr>
        <td>${esc(formatTime(entry.occurredAt))}</td><td>${esc(entry.actorName || personName(people, entry.actorId))}</td>
        <td>${esc(entryLabel(entry.entryType))}${entry.fieldName ? '<div class="muted">' + esc(fieldLabel(entry.fieldName)) + '</div>' : ''}</td>
        <td>${esc(values.before)}</td><td>${esc(values.after)}</td><td>${esc(note)}</td></tr>`;
    }).join('');
    const reassignments = (history.reassignments || []).map((row) => `<tr>
      <td>${esc(formatTime(row.createdAt))}</td><td>${esc(personName(people, row.previousReviewerId))}</td>
      <td>${esc(personName(people, row.newReviewerId))}</td><td>${esc(row.reason || NO_VALUE)}</td><td>${esc(sourceLabel(row.source))}</td></tr>`).join('');
    const comments=(history.comments||[]).map((row)=>`<tr><td>${esc(formatTime(row.createdAt))}</td><td>${esc(row.authorName||personName(people,row.authorId))}</td><td>${esc(row.body)}</td><td>${row.deleted?'已删除':(row.edited?'已编辑':'正常')}</td></tr>`).join('');
    const transfers=(history.businessTransfers||[]).map(row=>`<tr><td>${esc(formatTime(row.occurredAt))}</td><td>${esc(personName(people,row.previousEmployeeId))}</td><td>${esc(personName(people,row.nextEmployeeId))}</td><td>${esc(row.administratorName||personName(people,row.administratorId))}</td><td>${esc(row.reason)}</td></tr>`).join('');
    const handovers = (history.handovers || []).map((row) => `<tr>
      <td>${esc(formatTime(row.createdAt))}</td><td>${esc(personName(people, row.sourceUserId))}</td>
      <td>${esc(personName(people, row.targetUserId))}</td><td>${esc(personName(people, row.setByUserId))}</td></tr>`).join('');
    $('historyDetail').hidden = false;
    $('historyDetail').innerHTML = `<div class="card"><div class="row" style="margin-bottom:8px">
        <h3 style="margin:0">任务历史</h3>
        <span class="muted">原创建人：${esc(history.originalCreatorName || personName(people, history.originalCreatorId))} · 当前管理人：${esc(personName(people, history.businessOwnerId))} · 状态：${esc(stateLabel(history.executionState))} · 创建于 ${esc(formatTime(history.createdAt))}</span>
        <button class="ghost" id="historyClose">关闭</button></div>
      ${history.deleted ? '<div class="card"><b>该任务已删除</b><div class="muted">删除时间：' + esc(formatTime(history.deletedAt)) + ' · 删除人：' + esc(history.deletedByName || personName(people, history.deletedBy)) + (history.deleteReason ? ' · 原因：' + esc(history.deleteReason) : '') + '</div><p class="muted">版本、申请、审核、交接与接管记录保留为只读历史；任务详情、评论及其他业务操作不可用。</p></div>' : ''}
      ${exemptions.length ? '<div class="card"><b>无需审核原因</b><div class="muted">' + exemptions.map(esc).join('<br>') + '</div></div>' : ''}
      <h3>版本与负责人顺序</h3>
      <table><thead><tr><th>版本</th><th>状态</th><th>标题</th><th>负责人（有序）</th><th>排期</th><th>创建人</th><th>执行状态</th><th>创建时间</th></tr></thead><tbody>${versions || '<tr><td colspan="8">暂无版本。</td></tr>'}</tbody></table>
      <h3 style="margin-top:18px">操作记录</h3>
      <table><thead><tr><th>时间</th><th>操作人</th><th>操作</th><th>前值</th><th>后值</th><th>说明</th></tr></thead><tbody>${entries || '<tr><td colspan="6">暂无操作记录。</td></tr>'}</tbody></table>
      <h3 style="margin-top:18px">评论</h3>
      <table><thead><tr><th>时间</th><th>作者</th><th>评论</th><th>状态</th></tr></thead><tbody>${comments || '<tr><td colspan="4">无评论记录。</td></tr>'}</tbody></table>
      <h3 style="margin-top:18px">改派（审核人变化）</h3>
      <table><thead><tr><th>时间</th><th>原审核人</th><th>新审核人</th><th>原因</th><th>来源</th></tr></thead><tbody>${reassignments || '<tr><td colspan="5">无改派记录。</td></tr>'}</tbody></table>
      <h3 style="margin-top:18px">正式业务接管</h3><table><thead><tr><th>时间</th><th>原责任方</th><th>接管人</th><th>管理员办理人</th><th>原因</th></tr></thead><tbody>${transfers||'<tr><td colspan="5">无接管记录。</td></tr>'}</tbody></table>
      <h3 style="margin-top:18px">交接</h3>
      <table><thead><tr><th>时间</th><th>原负责人</th><th>新负责人</th><th>经办人</th></tr></thead><tbody>${handovers || '<tr><td colspan="4">无交接记录。</td></tr>'}</tbody></table>
    </div>`;
    $('historyClose').onclick = () => { $('historyDetail').hidden = true; $('historyDetail').innerHTML = ''; };
    $('historyDetail').scrollIntoView({ block: 'nearest' });
  } catch (error) { fail(error); }
}

function notificationStatus(row) {
  if (row.revokedAt) return '已撤回';
  if (row.hiddenAt) return '接收人已删除';
  if (row.expired) return '已过期';
  if (!row.deliveredAt) return '未送达';
  return row.readAt ? '已读' : '未读';
}

async function loadNotifications(offset) {
  state.notifications.offset = offset;
  try {
    const result = (await api('GET', '/api/v1/admin/notifications?limit=20&offset=' + offset)).body;
    state.notifications.total = result.total || 0;
    const query = $('notificationQuery').value.trim().toLowerCase();
    const wanted = $('notificationState').value;
    const rows = (result.items || []).filter((row) => {
      const status = notificationStatus(row);
      if (wanted && ((wanted === 'withdrawn' && status !== '已撤回') || (wanted === 'read' && status !== '已读')
        || (wanted === 'unread' && status !== '未读') || (wanted === 'expired' && status !== '已过期')
        || (wanted === 'hidden' && status !== '接收人已删除'))) return false;
      if (!query) return true;
      return [row.recipientName, row.title, row.summary, row.eventType].some((value) => String(value || '').toLowerCase().includes(query));
    });
    $('notificationRows').innerHTML = rows.map((row) => `<tr>
      <td>${esc(row.recipientName || row.recipientId)}</td>
      <td>${esc(row.title || row.summary || row.eventType || '—')}<div class="muted">${esc(row.eventType || '')}</div></td>
      <td>${esc(notificationStatus(row))}</td><td>${esc(formatTime(row.createdAt))}</td><td>${esc(formatTime(row.expiresAt))}</td>
      <td>${row.revokedAt || row.expired ? '' : `<button class="ghost" data-withdraw-event="${esc(row.eventId)}">撤回</button>`}</td></tr>`).join('')
      || '<tr><td colspan="6">没有符合条件的通知。</td></tr>';
    document.querySelectorAll('[data-withdraw-event]').forEach((button) => button.onclick = () => withdrawEvent(button.dataset.withdrawEvent));
    const pages = Math.ceil((result.total || 0) / 20) || 1;
    const page = Math.floor(offset / 20) + 1;
    $('notificationPager').innerHTML = `<button class="ghost" id="notificationPrev" ${offset <= 0 ? 'disabled' : ''}>上一页</button>
      <span class="muted">第 ${page} / ${pages} 页（共 ${result.total || 0} 条）</span>
      <button class="ghost" id="notificationNext" ${result.nextOffset == null ? 'disabled' : ''}>下一页</button>`;
    $('notificationPrev').onclick = () => loadNotifications(Math.max(0, offset - 20));
    $('notificationNext').onclick = () => { if (result.nextOffset != null) loadNotifications(result.nextOffset); };
  } catch (error) { fail(error); }
}

async function withdrawEvent(eventId) {
  const reason = await askText('撤回通知','',{label:'撤回原因',multiline:true,confirmText:'撤回'});
  if (reason === null) return;
  try {
    await api('POST', '/api/v1/admin/notifications/' + encodeURIComponent(eventId) + '/withdraw', { reason: reason.trim() || '管理员撤回' }, { key: newKey() });
    ok('通知已撤回：跳转与正文已移除，任务申请、业务结果和历史记录保持不变。');
    await loadNotifications(state.notifications.offset);
  } catch (error) { fail(error); }
}

/* Admin account */
async function loadAdminAccount() {
  if(state.user?.mustChangePassword)return;
  try{const account=(await api('GET','/api/v1/admin/account')).body;state.adminAccount=account;$('adminAccountName').value=account.accountName;$('adminDisplayName').value=account.displayName;}
  catch(error){$('adminAccountError').textContent=safeAdminMessage(error);}
}

$('adminAccountSave').onclick=async()=>{
  try{await api('PATCH','/api/v1/admin/account',{accountName:$('adminAccountName').value.trim(),displayName:$('adminDisplayName').value.trim()},{key:newKey(),ifMatch:'"'+state.adminAccount.rowVersion+'"'});logout();$('loginError').textContent='管理员账号已更新，请使用新账号重新登录';}
  catch(error){$('adminAccountError').textContent=safeAdminMessage(error);}
};
$('adminPasswordSave').onclick=async()=>{
  try{await api('POST','/api/v1/auth/password',{currentPassword:$('adminCurrentPassword').value,newPassword:$('adminNewPassword').value},{key:newKey()});$('adminCurrentPassword').value='';$('adminNewPassword').value='';logout();$('loginError').textContent='密码已更新，请重新登录';}
  catch(error){$('adminAccountError').textContent=safeAdminMessage(error);}
};

$('loginButton').onclick = login;
$('password').addEventListener('keydown', (event) => { if (event.key === 'Enter') login(); });
$('logout').onclick = logout;
$('employeeQuery').oninput = scheduleEmployeeLoad;
$('employeeQuery').addEventListener('keydown', (event) => {
  if (event.key !== 'Enter') return;
  clearTimeout(employeeLoadTimer);loadEmployees();
});
$('employeeDepartment').onchange = () => {renderEmployeeFilters();loadEmployees();};
$('employeeTeam').onchange = () => loadEmployees();
$('employeePlacement').onchange = () => loadEmployees();
$('employeeActive').onchange = () => loadEmployees();
$('employeePosition').onchange = () => loadEmployees();
$('employeeClear').onclick = () => {clearEmployeeFilters();loadEmployees();};
$('employeeRefresh').onclick=()=>state.employeeRefreshAfterSave?refreshAfterSave('员工资料','employeeRefresh'):reloadAll();
$('historySearch').onclick = () => loadHistory(0);
$('historyQuery').addEventListener('keydown', (event) => { if (event.key === 'Enter') loadHistory(0); });
$('historyState').onchange = () => loadHistory(0);
$('historyRequest').onchange = () => loadHistory(0);
$('historyDeleted').onchange = () => loadHistory(0);
$('historyReset').onclick = () => { $('historyQuery').value = ''; $('historyState').value = ''; $('historyRequest').value = ''; $('historyDeleted').value = ''; loadHistory(0); };
$('notificationRefresh').onclick = () => loadNotifications(0);
$('notificationQuery').oninput = () => loadNotifications(0);
$('notificationState').onchange = () => loadNotifications(0);
$('employeeSave').onclick = saveEmployee;
$('employeeCancel').onclick = () => $('employeeDialog').close();
$('positionCreate').onclick = async () => {
  const name=$('positionName').value.trim();
  if(!name){await fail('请填写职位名称');if(state.activeTab==='positions')$('positionName').focus();return;}
  $('positionCreate').disabled=true;
  try { await api('POST', '/api/v1/admin/positions', { name }, { key: newKey() }); $('positionName').value = ''; ok('职位已创建'); await reloadAll(); }
  catch (error) { fail(error); }
  finally { $('positionCreate').disabled=false; }
};
$('companyCreate').onclick = async () => {
  try { await api('POST', '/api/v1/admin/company/items', { body: $('companyBody').value.trim() }, { key: newKey() }); $('companyBody').value = ''; ok('公司信息已创建'); renderCompany(); }
  catch (error) { fail(error); }
};
$('offWorkSave').onclick = async () => {
  try { await api('PUT', '/api/v1/admin/company/off-work-time', { offWorkTime: $('offWorkTime').value.trim() }, { key: newKey() }); ok('下班时刻已保存，仅适用于之后的排期'); renderCompany(); }
  catch (error) { fail(error); }
};

$('holidayYear').value = new Intl.DateTimeFormat('en', { year: 'numeric', timeZone: 'Asia/Shanghai' }).format(new Date());
$('holidayRefreshForm').onsubmit = async (event) => {
  event.preventDefault();
  const button = $('holidayRefresh'), result = $('holidayResult');
  if (button.disabled || !$('holidayRefreshForm').reportValidity()) return;
  const year = $('holidayYear').value, epoch = state.epoch || 0;
  button.disabled = true;
  button.textContent = '正在刷新…';
  result.className = 'muted';
  result.textContent = '正在获取 ' + year + ' 年节假日…';
  try {
    const { body } = await api('POST', '/api/v1/admin/calendar/holidays/' + year + '/refresh', undefined, { key: newKey() });
    result.className = 'ok';
    result.textContent = year + ' 年节假日已刷新，共 ' + body.days.length + ' 条。';
  } catch (error) {
    if (epoch === (state.epoch || 0)) {
      result.className = 'error';
      result.textContent = safeAdminMessage(error);
    }
  } finally {
    button.disabled = false;
    button.textContent = '刷新节假日';
  }
};

$('historySearch').onclick = () => loadHistory(0);
$('historyQuery').addEventListener('keydown', (event) => { if (event.key === 'Enter') loadHistory(0); });
$('historyState').onchange = () => loadHistory(0);
$('historyRequest').onchange = () => loadHistory(0);
$('historyDeleted').onchange = () => loadHistory(0);
$('historyReset').onclick = () => { $('historyQuery').value = ''; $('historyState').value = ''; $('historyRequest').value = ''; $('historyDeleted').value = ''; loadHistory(0); };
$('notificationRefresh').onclick = () => loadNotifications(0);
$('notificationQuery').oninput = () => loadNotifications(0);
$('notificationState').onchange = () => loadNotifications(0);
