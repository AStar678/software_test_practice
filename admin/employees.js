/* Employee directory, filters and saving */
let employeeLoadTimer=null,employeeLoadSequence=0;
function employeeSearchBody() {
  const body={};
  const query=$('employeeQuery').value.trim();
  if(query)body.q=query;
  for(const [id,key] of [['employeeDepartment','departmentId'],['employeeTeam','teamId'],
    ['employeePlacement','placementType'],['employeeActive','active'],['employeePosition','positionId']]) {
    const value=$(id).value;
    if(value)body[key]=value;
  }
  return body;
}
async function loadEmployees({reportErrors=true}={}) {
  const sequence=++employeeLoadSequence,epoch=state.epoch||0;
  try {
    // The body carries any full identity number; the URL, logs and error text never do.
    const body=(await api('POST','/api/v1/admin/employees/search',employeeSearchBody())).body;
    if(sequence!==employeeLoadSequence||epoch!==(state.epoch||0))return;
    state.employees=body.items||[];
    state.employeeTotal=body.total||0;
    $('employeeHint').className='muted';
    renderEmployees();
    return true;
  } catch(error) {
    if(sequence!==employeeLoadSequence||epoch!==(state.epoch||0))return;
    if(error.status===403||error.status===401){exitAdminSession(error);return false;}
    // A failed search keeps the previous list and offers a retry instead of faking an empty directory.
    $('employeeHint').className='error';
    $('employeeHint').textContent='搜索加载失败，已保留上一次结果。请重试。';
    if(reportErrors)fail(error);
    return false;
  }
}
function scheduleEmployeeLoad() {
  employeeLoadSequence++;
  clearTimeout(employeeLoadTimer);
  employeeLoadTimer=setTimeout(loadEmployees,250);
}
function syncSelect(select,items,empty,label='name') {
  const current=select.value;
  options(select,items,{label,empty});
  if(current&&items.some(item=>item.id===current))select.value=current;
}
function renderEmployeeFilters() {
  if(!state.structure)return;
  syncSelect($('employeeDepartment'),state.structure.departments,'全部部门');
  const department=$('employeeDepartment').value;
  syncSelect($('employeeTeam'),state.structure.teams.filter(team=>!department||team.departmentId===department),'全部团队');
  syncSelect($('employeePosition'),state.structure.positions,'全部职位');
}
function clearEmployeeFilters() {
  $('employeeQuery').value='';$('employeeDepartment').value='';$('employeeTeam').value='';
  $('employeePlacement').value='';$('employeeActive').value='';$('employeePosition').value='';
  renderEmployeeFilters();
}

function options(select, items, { value = 'id', label = 'name', empty = null } = {}) {
  select.innerHTML = '';
  if (empty !== null) { const option = document.createElement('option'); option.value = ''; option.textContent = empty; select.appendChild(option); }
  items.forEach((item) => { const option = document.createElement('option'); option.value = item[value]; option.textContent = item[label]; select.appendChild(option); });
}

/* Employee list rendering */
function renderEmployees() {
  const rows=state.employees.map(e=>`<tr>
    <td>${esc(e.displayName)}</td><td>${esc(e.loginPhone||'未设置')}</td>
    <td>${esc(e.idCardNoMasked||'未设置')}</td>
    <td>${esc(e.hireDate||'未设置')}</td><td>${esc(e.departmentName||'公司')} / ${esc(e.positionName||'—')}</td><td>${esc(e.teamName||'—')}</td>
    <td>${esc(e.managerName||'—')}</td><td>${esc(PLACEMENT_LABELS[e.placementType]||'—')}</td><td>${e.active?'在任':'已停用'}</td>
    <td><button class="ghost" data-edit="${esc(e.id)}">编辑资料</button>${e.active?`<button class="ghost" data-offboard="${esc(e.id)}">办理离职</button><button class="ghost" data-reset="${esc(e.id)}">重置密码</button>`:''}</td></tr>`).join('');
  $('employeeRows').innerHTML=rows||'<tr><td colspan="10">没有符合条件的员工。</td></tr>';
  $('employeeHint').textContent=`共 ${state.employeeTotal} 名员工。`;
  document.querySelectorAll('[data-edit]').forEach(b=>b.onclick=()=>openEmployee(b.dataset.edit).catch(error=>fail(error)));
  document.querySelectorAll('[data-offboard]').forEach(b=>b.onclick=()=>openOffboarding(b.dataset.offboard).catch(error=>fail(error)));
  document.querySelectorAll('[data-reset]').forEach(b=>b.onclick=async()=>{
    const employee=state.employees.find(e=>e.id===b.dataset.reset)||(state.allEmployees||[]).find(e=>e.id===b.dataset.reset);
    if(!employee)return;
    if(!await askConfirmation('确认重置“'+employee.displayName+'”的密码？\n原密码将失效，所有设备上的登录会话将被撤销。\n系统会显示一次新的临时密码，请自行交给员工；员工下次登录必须先改密。',{title:'重置密码',confirmText:'重置密码'}))return;
    b.disabled=true;
    try {const r=(await api('POST','/api/v1/admin/employees/'+b.dataset.reset+'/password-reset',undefined,{key:newKey()})).body;
      if(r.initialPassword)showEmployeePasswords([{name:employee.displayName,password:r.initialPassword}]);
      else ok('请求已处理；临时密码不再回显。');
    }catch(error){fail(error);}finally{b.disabled=false;}
  });
}

/* Employee profile dialog */
async function openEmployee(id) {
  try {
    const employee=(await api('GET','/api/v1/admin/employees/'+id)).body;
    state.editing=employee;
    $('employeeId').value=id;$('employeeDialogTitle').textContent='编辑员工资料 · 登录手机号';
    $('fDisplayName').value=employee.displayName||'';$('fPhone').value=employee.loginPhone||'';
    $('fIdCard').value=employee.idCardNo||'';
    $('fIdCardHint').textContent=employee.idCardNo?'仅管理员可见，员工列表脱敏显示。':'尚未录入。请补录18位身份证号。';
    $('fHireDate').value=employee.hireDate||'';
    clearEmployeeFieldErrors('f');
    $('employeeError').textContent='';$('employeeSave').textContent='保存';$('employeeDialog').showModal();
  } catch(error) { fail(error); }
}
async function saveEmployee() {
  const id=$('employeeId').value;
  if(!id){$('employeeError').textContent='请从员工列表选择要编辑的员工';return;}
  $('employeeSave').disabled=true;
  clearEmployeeFieldErrors('f');
  $('employeeError').textContent='';
  try {
    const detail=(await api('GET','/api/v1/admin/employees/'+id)).body;
    const displayName=$('fDisplayName').value.trim();
    const phone=$('fPhone').value.trim();
    // Only an actually changed field must satisfy the new format. Re-sending an unchanged legacy
    // name or phone never blocks an unrelated correction, and no unchanged field is sent at all.
    const nameChanged=displayName!==(detail.displayName||'');
    const phoneChanged=phone!==(detail.loginPhone||'');
    const nameError=nameChanged?employeeNameFieldError(displayName):'';
    const phoneError=phoneChanged?employeePhoneFieldError(phone):'';
    setFieldFeedback('fDisplayName','fDisplayNameError',nameError);
    setFieldFeedback('fPhone','fPhoneError',phoneError);
    if(nameError||phoneError)return;
    const body={};
    if(nameChanged)body.displayName=displayName;
    if(phoneChanged)body.phone=phone;
    const hireDate=$('fHireDate').value;
    if(hireDate!==(detail.hireDate||''))body.hireDate=hireDate||null;
    const idCard=$('fIdCard').value.trim();
    if(idCard!==(detail.idCardNo||'')){
      if(!idCard)throw new Error('请填写18位身份证号');
      body.idCardNo=idCard;
    }
    if(!Object.keys(body).length){ok('资料未变化');return;}
    await api('PATCH','/api/v1/admin/employees/'+id,body,{key:newKey(),ifMatch:'"'+detail.rowVersion+'"'});
    $('employeeDialog').close();state.editing=null;
    await refreshAfterSave('员工资料','employeeRefresh');
  } catch(error) { $('employeeError').textContent=safeAdminMessage(error); }
  finally { $('employeeSave').disabled=false; }
}

/* Offboarding inventory and submit */
function personLabel(person) {
  const unit=[person.departmentName,person.teamName].filter(Boolean).join(' / ');
  return unit ? person.displayName + '（' + unit + '）' : person.displayName;
}
function offboardingCandidateList(kind) {
  const inv=state.offboarding?.inventory;
  if(!inv)return [];
  if(kind==='successor')return inv.successorCandidates||[];
  if(kind==='takeover')return inv.takeoverCandidates||[];
  return inv.handoverCandidates||[];
}
function candidateOptionMarkup(kind,selected,allowRemove,placeholder) {
  let html=`<option value="">${esc(placeholder)}</option>`;
  if(allowRemove)html+=`<option value="remove"${selected==='remove'?' selected':''}>仅移除该员工</option>`;
  for(const person of offboardingCandidateList(kind))
    html+=`<option value="${esc(person.id)}"${person.id===selected?' selected':''}>${esc(personLabel(person))}</option>`;
  return html;
}
function candidateSelect(kind,id,attrs,selected,allowRemove,placeholder) {
  return `<select id="${esc(id)}" data-candidate-kind="${kind}" data-allow-remove="${allowRemove?'true':'false'}" data-placeholder="${esc(placeholder)}" ${attrs}>${candidateOptionMarkup(kind,selected,allowRemove,placeholder)}</select>`;
}
function filterCandidateSelect(select,query) {
  const kind=select.dataset.candidateKind,allowRemove=select.dataset.allowRemove==='true';
  const placeholder=select.dataset.placeholder||'请选择',current=select.value;
  const needle=query.trim().toLowerCase();
  const list=offboardingCandidateList(kind).filter(person=>!needle
    ||[person.displayName,person.departmentName,person.teamName].filter(Boolean).some(value=>String(value).toLowerCase().includes(needle)));
  let html=`<option value="">${esc(placeholder)}</option>`;
  if(allowRemove)html+=`<option value="remove">仅移除该员工</option>`;
  for(const person of list)html+=`<option value="${esc(person.id)}">${esc(personLabel(person))}</option>`;
  // The current choice survives filtering even when its name no longer matches the search.
  if(current&&current!=='remove'&&!list.some(person=>person.id===current)){
    const person=offboardingCandidateList(kind).find(row=>row.id===current);
    if(person)html+=`<option value="${esc(person.id)}">${esc(personLabel(person))}</option>`;
  }
  select.innerHTML=html;select.value=current;
  updateOffboardingSubmitState();
}
async function openOffboarding(id) {
  const epoch=state.epoch||0;
  try {
    const inventory=(await api('GET','/api/v1/admin/employees/'+id+'/offboarding')).body;
    if(!['employees','hr-employees'].includes(state.activeTab)||epoch!==(state.epoch||0))return;
    if(!inventory.hasWork&&inventory.canOffboard){
      const reason=await askText('确认离职','',{message:`确认办理${inventory.employee.displayName}的离职？\n账号将停用，所有登录会话将失效。`,
        label:'离职原因',required:true,maxLength:500,confirmText:'确认离职'});
      if(reason===null||epoch!==(state.epoch||0))return;
      await commitOffboarding(inventory,{reason:reason.trim()});
      return;
    }
    state.offboarding={inventory};
    $('offboardingReason').value='';$('offboardingError').textContent='';$('offboardingReloadRow').hidden=true;
    renderOffboarding();
    state.activeTab='offboarding';
    document.querySelectorAll('section').forEach(section=>section.classList.remove('active'));
    $('tab-offboarding').classList.add('active');
    $('offboardingTitle').textContent='离职交接：'+(inventory.employee.displayName||'');
    window.scrollTo({top:0,behavior:'auto'});
  } catch(error) { fail(error); }
}
function closeOffboarding() {
  state.offboarding=null;
  const tab=state.sessionPurpose==='hr'?'hr-employees':'employees';
  selectTab(tab,document.querySelector(`[data-tab="${tab}"]`));
}
function renderOffboarding() {
  const inv=state.offboarding.inventory,employee=inv.employee;
  let html=`<p class="muted">${esc(PLACEMENT_LABELS[employee.placementType]||employee.placementType||'员工')} · ${esc(employee.departmentName||'公司')} / ${esc(employee.teamName||'—')} · ${esc(employee.positionName||'—')}</p>`;
  if(inv.blockers.length)html+=`<div class="error">${inv.blockers.map(blocker=>esc(blocker.message)).join('；')}</div>`;
  if(!inv.hasWork) {
    html+='<p class="muted">该员工没有需要交接的任务、管理权、岗位继任或待审事项，确认原因后可直接办理离职。</p>';
  } else {
    html+='<h3>任务执行交接</h3>';
    if(inv.executionAssignments.length) {
      for(const task of inv.executionAssignments) {
        const others=task.owners.filter(owner=>owner.id!==inv.employeeId);
        html+=`<div class="offboarding-row"><strong>${esc(task.title)}</strong>`;
        if(task.blockedByPending) {
          html+='<p class="error">该任务仍有他人待审申请，需先由业务方办结后才能执行交接。</p></div>';
          continue;
        }
        const allowRemove=!task.replacementRequired;
        const placeholder=allowRemove?'选择仅移除或指定接手人':'请选择接手人（唯一负责人必须指定）';
        html+=`<p class="muted">当前负责人：${esc(task.owners.map(owner=>owner.displayName).join('、'))}；其他有效负责人：${others.length?esc(others.map(owner=>owner.displayName).join('、')):'无'}</p>
          <div class="row"><input data-candidate-filter="handover" data-target="${esc('handover-'+task.taskId)}" placeholder="按姓名搜索接手人" aria-label="搜索执行接手人">
          ${candidateSelect('handover','handover-'+task.taskId,`data-handover-task="${esc(task.taskId)}"`,'',allowRemove,placeholder)}</div>
          ${task.replacementRequired?'<p class="muted">该任务只有这一位有效负责人，必须指定接手人。</p>':''}
        </div>`;
      }
    } else html+='<p class="muted">没有需要执行交接的未完成任务。</p>';

    html+='<h3>任务管理权接管</h3>';
    if(inv.managedTasks.length) {
      for(const task of inv.managedTasks) {
        html+=`<div class="offboarding-row"><strong>${esc(task.title)}</strong>
          <p class="muted">${esc(STATE_LABELS[task.executionState]||task.executionState)} · 已发布任务的后续管理权需逐项接管</p>
          <div class="row"><input data-candidate-filter="takeover" data-target="${esc('takeover-'+task.taskId)}" placeholder="按姓名搜索接管人" aria-label="搜索管理权接管人">
          ${candidateSelect('takeover','takeover-'+task.taskId,`data-takeover-task="${esc(task.taskId)}"`,'',false,'请选择接管人')}</div>
        </div>`;
      }
    } else html+='<p class="muted">没有需要接管的已发布任务。</p>';

    if(inv.successionRequired) {
      html+=`<h3>岗位继任</h3><div class="offboarding-row"><strong>${esc(PLACEMENT_LABELS[employee.placementType]||'单位负责人')}</strong>
        <div class="row"><input data-candidate-filter="successor" data-target="offboardingSuccessor" placeholder="按姓名搜索继任人" aria-label="搜索岗位继任人">
        ${candidateSelect('successor','offboardingSuccessor','', '',false,'请选择继任人')}</div></div>`;
    }

    html+='<h3>待审申请</h3>';
    if(!inv.pendingRequests.length)html+='<p class="muted">没有待审申请。</p>';
    const own=inv.pendingRequests.filter(request=>request.result==='withdraw');
    if(own.length) {
      html+=`<div class="card"><strong>本人提交，确认后撤销（共 ${own.length} 项）</strong><ul>${own.map(request=>`<li>任务「${esc(request.title)}」的${esc(request.kindLabel)}申请 · ${esc(request.resultLabel)}</li>`).join('')}</ul>
        <label style="display:flex;gap:8px;align-items:center;margin:0"><input type="checkbox" id="offboardingConfirmOwn"> 确认撤销以上 ${own.length} 项本人待审申请</label></div>`;
    }
    const reassign=inv.pendingRequests.filter(request=>!request.selfSubmitted&&request.result==='reassign');
    if(reassign.length)html+=`<div class="card"><strong>由本人审批，将重新分配</strong><ul>${reassign.map(request=>`<li>任务「${esc(request.title)}」的${esc(request.kindLabel)}申请 · 改派给原申请人的当前直属上级</li>`).join('')}</ul></div>`;
    const blockedRequests=inv.pendingRequests.filter(request=>request.result==='blocked');
    if(blockedRequests.length)html+=`<div class="card"><strong>无法随离职处理</strong><ul>${blockedRequests.map(request=>`<li>任务「${esc(request.title)}」的${esc(request.kindLabel)}申请 · ${esc(request.blocker||'请先由业务方办结')}</li>`).join('')}</ul></div>`;
    const expiring=inv.pendingRequests.filter(request=>request.result==='expire');
    if(expiring.length)html+=`<div class="card"><strong>已到截止时间</strong><ul>${expiring.map(request=>`<li>任务「${esc(request.title)}」的${esc(request.kindLabel)}申请 · 将按到期失效</li>`).join('')}</ul></div>`;
  }
  $('offboardingBody').innerHTML=html;
  document.querySelectorAll('[data-candidate-filter]').forEach(input=>{
    const select=document.getElementById(input.dataset.target);
    if(select)input.oninput=()=>filterCandidateSelect(select,input.value);
  });
  document.querySelectorAll('[data-handover-task],[data-takeover-task],#offboardingSuccessor').forEach(select=>{
    select.onchange=updateOffboardingSubmitState;
  });
  const confirmBox=$('offboardingConfirmOwn');if(confirmBox)confirmBox.onchange=updateOffboardingSubmitState;
  updateOffboardingSubmitState();
}
function updateOffboardingSubmitState() {
  const button=$('offboardingSave');
  if(!state.offboarding){button.disabled=true;return;}
  const inv=state.offboarding.inventory;
  let ready=inv.canOffboard&&!inv.blockers.length;
  if(ready)for(const select of document.querySelectorAll('[data-handover-task]'))if(!select.value){ready=false;break;}
  if(ready)for(const select of document.querySelectorAll('[data-takeover-task]'))if(!select.value){ready=false;break;}
  if(ready&&inv.successionRequired){const select=$('offboardingSuccessor');if(!select||!select.value)ready=false;}
  if(ready&&inv.pendingRequests.some(request=>request.result==='withdraw')){
    const checkbox=$('offboardingConfirmOwn');if(!checkbox||!checkbox.checked)ready=false;
  }
  button.disabled=!ready;
}
async function submitOffboarding() {
  const context=state.offboarding;
  if(!context)return;
  const inv=context.inventory,errorEl=$('offboardingError');
  errorEl.textContent='';$('offboardingReloadRow').hidden=true;
  if(inv.blockers.length){errorEl.textContent=inv.blockers.map(blocker=>blocker.message).join('；');return;}
  const reason=$('offboardingReason').value.trim();
  if(!reason){errorEl.textContent='请填写离职原因';return;}
  const body={reason};
  if(inv.successionRequired){
    const successor=$('offboardingSuccessor');
    if(!successor||!successor.value){errorEl.textContent='请选择岗位继任人';return;}
    body.successorEmployeeId=successor.value;
  }
  const handovers=[];
  for(const select of document.querySelectorAll('[data-handover-task]')) {
    if(!select.value){errorEl.textContent='请为每一项未完成任务选择执行交接方式';return;}
    const task=inv.executionAssignments.find(row=>row.taskId===select.dataset.handoverTask);
    if(!task)continue;
    handovers.push(select.value==='remove'
      ?{taskId:task.taskId,taskVersion:task.taskVersion,action:'remove'}
      :{taskId:task.taskId,taskVersion:task.taskVersion,action:'replace',replacementEmployeeId:select.value});
  }
  if(handovers.length)body.executionHandovers=handovers;
  const transfers=[];
  for(const select of document.querySelectorAll('[data-takeover-task]')) {
    if(!select.value){errorEl.textContent='请为每一项已发布任务选择管理权接管人';return;}
    const task=inv.managedTasks.find(row=>row.taskId===select.dataset.takeoverTask);
    if(!task)continue;
    transfers.push({taskId:task.taskId,taskVersion:task.taskVersion,ownerVersion:task.ownerVersion,
      previousEmployeeId:inv.employeeId,nextEmployeeId:select.value,reason});
  }
  if(transfers.length)body.businessTransfers=transfers;
  const own=inv.pendingRequests.filter(request=>request.selfSubmitted);
  const withdrawals=own.filter(request=>request.result==='withdraw');
  if(withdrawals.length) {
    const checkbox=$('offboardingConfirmOwn');
    if(!checkbox||!checkbox.checked){errorEl.textContent='请确认撤销本人待审申请';return;}
  }
  if(own.length)body.ownPendingWithdrawals=own.map(request=>({requestId:request.requestId,rowVersion:request.requestVersion}));
  const listed=withdrawals.map(request=>'「'+request.title+'」的'+request.kindLabel+'申请').join('、');
  const withdrawalSummary=listed?`\n将撤销 ${withdrawals.length} 项本人待审申请：${listed}`:'';
  $('offboardingSave').disabled=true;
  try {
    if(!await askConfirmation(`确认办理${inv.employee.displayName}的离职？${withdrawalSummary}\n交接安排与账号停用将一次生效，所有登录会话将失效。`,{title:'确认离职',confirmText:'确认离职'}))return;
    await commitOffboarding(inv,body);
  } catch(error) {
    const stale=['VERSION_CONFLICT','PRECONDITION_REQUIRED','AUTHORIZATION_CHANGED','OFFBOARDING_PENDING_STALE',
      'OFFBOARDING_PENDING_CONFIRMATION','OFFBOARDING_PENDING_BLOCKED'].includes(error.code)||[409,412,428].includes(error.status);
    // A conflict keeps every entered choice on screen and asks for an explicit re-read.
    errorEl.textContent=safeAdminMessage(error)+(stale?' 请点击“重新读取”后再试。':'');
    if(stale)$('offboardingReloadRow').hidden=false;
  } finally {
    if(state.offboarding)updateOffboardingSubmitState();
  }
}
async function commitOffboarding(inventory,body) {
  const result=(await api('POST','/api/v1/admin/employees/'+inventory.employeeId+'/offboard',body,
    {key:newKey(),ifMatch:'"'+inventory.rowVersion+'"'})).body;
  state.offboarding=null;
  if(state.sessionPurpose==='hr')await reloadHrPersonnel();
  else {clearEmployeeFilters();await reloadAll();}
  const tab=state.sessionPurpose==='hr'?'hr-employees':'employees';
  selectTab(tab,document.querySelector(`[data-tab="${tab}"]`));
  ok(`已办理离职：撤销 ${result.sessionsRevoked||0} 个登录会话，刷新 ${result.refreshedRequests||0} 条待审路线`);
}
async function reloadOffboarding() {
  if(!state.offboarding)return;
  try {
    const inventory=(await api('GET','/api/v1/admin/employees/'+state.offboarding.inventory.employeeId+'/offboarding')).body;
    state.offboarding={inventory};
    $('offboardingError').textContent='';$('offboardingReloadRow').hidden=true;
    renderOffboarding();
    $('offboardingTitle').textContent='离职交接：'+(inventory.employee.displayName||'');
  } catch(error) { fail(error); }
}

$('offboardingSave').onclick=submitOffboarding;
$('offboardingCancel').onclick=closeOffboarding;
$('offboardingBack').onclick=closeOffboarding;
$('offboardingReload').onclick=reloadOffboarding;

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

$('employeeSave').onclick = saveEmployee;
$('employeeCancel').onclick = () => $('employeeDialog').close();
