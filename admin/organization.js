/* Organization structure and health */
function renderStructure() {
  const {positions,organization,constraints}=state.structure;
  $('scope').textContent=organization.name;
  $('positionRows').innerHTML=positions.map(p=>`<tr><td>${esc(p.name)}</td><td>${esc(p.sortOrder||0)}</td><td><button class="ghost" data-position="${esc(p.id)}">重命名</button></td></tr>`).join('');
  document.querySelectorAll('[data-position]').forEach(button=>button.onclick=async()=>{
    const p=positions.find(row=>row.id===button.dataset.position),name=await askText('重命名职位',p.name,{label:'职位名称',required:true});if(name===null)return;
    try {await api('PATCH','/api/v1/admin/positions/'+p.id,{name},{key:newKey(),ifMatch:'"'+p.rowVersion+'"'});await reloadAll();}catch(error){fail(error);}
  });
  renderOrganizationHealth(constraints);
  renderEmployeeFilters();
}
function renderOrganizationHealth(constraints) {
  const card=$('healthCard');
  card.replaceChildren();
  if(constraints.formalWritesReady){card.hidden=true;return;}
  card.hidden=false;
  const summary=document.createElement('p');summary.className='error';summary.textContent='当前组织需要处理以下问题：';card.appendChild(summary);
  const list=document.createElement('ul');
  for(const blocker of constraints.blockers||[]){
    const item=document.createElement('li');item.textContent=organizationIssueMessage(blocker);list.appendChild(item);
  }
  card.appendChild(list);
}
function organizationIssueMessage(blocker) {
  const messages={
    FIXED_FOUNDER_REQUIRED:'请设置公司唯一的固定创始人',
    DEPARTMENT_HEAD_REQUIRED:'部门缺少负责人',TEAM_HEAD_REQUIRED:'团队缺少负责人',
    DUPLICATE_DEPARTMENT_HEAD:'部门存在多位负责人',DUPLICATE_TEAM_HEAD:'团队存在多位负责人',
    POSITION_REQUIRED:'员工尚未选择展示职位',PLACEMENT_REQUIRED:'员工尚未安排组织位置',
    TEAM_REQUIRED:'员工或团队负责人尚未选择部门和团队',MANAGER_REQUIRED:'员工缺少有效直属上级',
    TEAM_DEPARTMENT_MISSING:'团队所属部门不存在',TEAM_DEPARTMENT_MISMATCH:'员工的团队与部门不匹配',
    PLACEMENT_DEPARTMENT_MISSING:'员工所属部门不存在',PLACEMENT_EMPLOYEE_INACTIVE_OR_MISSING:'组织位置关联了已停用或不存在的员工',
    FOUNDER_COMPANY_ONLY:'创始人应处于公司层，不归属部门或团队',DEPARTMENT_HEAD_SHAPE:'部门负责人应归属部门，不归属团队',
    MANAGEMENT_CYCLE:'上下级关系存在循环',INVALID_PLACEMENT_TYPE:'员工组织身份无效',
    NESTED_DEPARTMENT:'部门不能嵌套在其他部门下',NESTED_TEAM:'团队不能嵌套在其他团队下',
    INDEPENDENT_ADMIN_REQUIRED:'公司需要一位有效的独立管理员',ADMIN_BUSINESS_REFERENCE_REPAIR_REQUIRED:'管理员账号与员工身份尚未正确分离',
    EMPLOYEE_LOGIN_PHONE_REQUIRED:'存在尚未设置登录手机号的员工',EMPLOYEE_LOGIN_PHONE_DUPLICATE:'存在登录手机号重复的员工',
    INVALID_COMPANY_REFERENCE:'存在无效或跨公司的组织关联',DUPLICATE_ID:'存在重复的组织记录'
  };
  const [code,...references]=blocker.split(':'),id=references.at(-1);
  const person=(state.structure.employees||[]).find(e=>e.id===id);
  const unit=[...state.structure.departments,...state.structure.teams,...(state.planDraft?.departments||[]),...(state.planDraft?.teams||[])].find(u=>u.id===id);
  const name=person?.displayName||unit?.name;
  return (messages[code]||'存在需要检查的组织数据问题')+(name?'：'+name:'');
}

/* Organization adjustment plan */
function plannedFounderId() {
  return state.structure?.organization.founderEmployeeId||state.planDraft?.founderEmployeeId||null;
}

function resetPlan() {
  if(!state.structure)return;
  const source=state.structure;
  state.planVersion=source.rowVersion;
  state.planDraft={reason:'',departments:structuredClone(source.departments),teams:structuredClone(source.teams),
    placements:structuredClone(source.placements),expectedEmployees:structuredClone(source.expectedEmployees)};
  // Invalid legacy mappings are deliberately presented as unfilled positions for controlled repair.
  source.employees.filter(e=>e.active&&!state.planDraft.placements.some(p=>p.employeeId===e.id)).forEach(e=>
    state.planDraft.placements.push({employeeId:e.id,placementType:e.id===source.organization.founderEmployeeId?'founder':'employee',departmentId:null,teamId:null,positionId:null}));
  state.planRemovedUnits=new Map();
  $('planReason').value='';$('planError').textContent='';renderPlan();
}
function planSelect(items,value,label,attrs,empty='请选择') {
  const entries=[{id:'',name:empty},...items];
  if(value&&!items.some(i=>i.id===value))entries.push({id:value,name:'原归属已删除，请选择去向'});
  return `<select ${attrs}>${entries.map(i=>`<option value="${esc(i.id)}"${i.id===(value||'')?' selected':''}>${esc(i[label]||i.name)}</option>`).join('')}</select>`;
}
function renderPlan() {
  const draft=state.planDraft;if(!draft)return;
  const removals=['departments','teams'].flatMap(kind=>state.structure[kind].filter(unit=>!draft[kind].some(u=>u.id===unit.id)).map(unit=>({kind,unit})));
  $('planRemovals').hidden=!removals.length;
  $('planRemovals').innerHTML=removals.length?'<strong>保存后将删除以下单位</strong>'+removals.map(({kind,unit})=>`<div class="row"><span>${kind==='teams'?'团队':'部门'}：${esc(unit.name)}</span><button class="ghost" data-restore-unit="${esc(unit.id)}" data-kind="${kind}">撤销删除</button></div>`).join(''):'';
  document.querySelectorAll('[data-restore-unit]').forEach(button=>button.onclick=()=>{
    const kind=button.dataset.kind,unit=state.planRemovedUnits.get(button.dataset.restoreUnit)||state.structure[kind].find(u=>u.id===button.dataset.restoreUnit);
    draft[kind].push(structuredClone(unit));renderPlan();
  });
  const fixedFounderId=state.structure.organization.founderEmployeeId,founderId=plannedFounderId();
  const allPeople=state.allEmployees||[];
  const founder=allPeople.find(e=>e.id===founderId);
  $('planFounder').innerHTML='<h3>公司创始人</h3>'+(founderId?
    `<p><strong>${esc(founder?.displayName||'姓名待确认')}</strong> · 固定创始人</p>`:
    '<p class="muted">公司尚未设置创始人。请到员工页办理入职并选择创始人身份。</p>');
  $('planUnits').innerHTML=['departments','teams'].map(kind=>`<h3>${kind==='teams'?'团队':'部门'}</h3>
    <button class="ghost" data-add-unit="${kind}">添加${kind==='teams'?'团队':'部门'}</button>
    <table><thead><tr><th>名称</th>${kind==='teams'?'<th>所属部门</th>':''}<th>负责人</th><th></th></tr></thead><tbody>${draft[kind].map(unit=>{
      const head=draft.placements.find(p=>p.placementType===(kind==='teams'?'team_head':'department_head')&&p[kind==='teams'?'teamId':'departmentId']===unit.id);
      const person=head&&allPeople.find(e=>e.id===head.employeeId);
      return `<tr><td><input data-unit="${unit.id}" data-kind="${kind}" value="${esc(unit.name)}" aria-label="单位名称"></td>
      ${kind==='teams'?`<td>${planSelect(draft.departments,unit.departmentId,'name',`data-team-department="${unit.id}"`)}</td>`:''}
      <td>${esc(person?.displayName||'请在下方安排负责人')}</td><td><button class="ghost" data-remove-unit="${unit.id}" data-kind="${kind}">${state.structure[kind].some(u=>u.id===unit.id)?'标记删除':'取消新增'}</button></td></tr>`;
    }).join('')}</tbody></table>`).join('');
  document.querySelectorAll('[data-add-unit]').forEach(button=>button.onclick=async()=>{
    const name=await askText(button.dataset.addUnit==='teams'?'添加团队':'添加部门','',{label:'名称',required:true,confirmText:'添加'});if(name===null)return;
    draft[button.dataset.addUnit].push({id:crypto.randomUUID(),name:name.trim(),...(button.dataset.addUnit==='teams'?{departmentId:null}:{})});renderPlan();
  });
  document.querySelectorAll('[data-remove-unit]').forEach(button=>button.onclick=()=>{
    state.planRemovedUnits.set(button.dataset.removeUnit,structuredClone(draft[button.dataset.kind].find(u=>u.id===button.dataset.removeUnit)));
    draft[button.dataset.kind]=draft[button.dataset.kind].filter(u=>u.id!==button.dataset.removeUnit);renderPlan();
  });
  document.querySelectorAll('[data-unit]').forEach(input=>input.oninput=()=>{draft[input.dataset.kind].find(u=>u.id===input.dataset.unit).name=input.value;});
  document.querySelectorAll('[data-team-department]').forEach(select=>select.onchange=()=>{draft.teams.find(u=>u.id===select.dataset.teamDepartment).departmentId=select.value||null;renderPlan();});
  $('planPeople').innerHTML=`<table><thead><tr><th>员工</th><th>组织身份</th><th>部门</th><th>团队</th><th>展示职位（必填）</th></tr></thead><tbody>${draft.placements.map(p=>{
    const person=allPeople.find(e=>e.id===p.employeeId);
    const isFounder=p.employeeId===founderId;
    return `<tr><td>${esc(person?.displayName||p.employeeId)}</td>
      <td>${isFounder?(fixedFounderId?'创始人（固定）':'创始人（待保存）'):planSelect(Object.entries(PLACEMENT_LABELS).filter(([id])=>id!=='founder').map(([id,name])=>({id,name})),p.placementType,'name',`data-place="${p.employeeId}" data-field="placementType"`)}</td>
      <td>${p.placementType==='founder'?'公司':planSelect(draft.departments,p.departmentId,'name',`data-place="${p.employeeId}" data-field="departmentId"`)}</td>
      <td>${['founder','department_head'].includes(p.placementType)?'—':planSelect(draft.teams.filter(t=>t.departmentId===p.departmentId),p.teamId,'name',`data-place="${p.employeeId}" data-field="teamId"`)}</td>
      <td>${planSelect(state.structure.positions,p.positionId,'name',`data-place="${p.employeeId}" data-field="positionId"`)}</td></tr>`;
  }).join('')}</tbody></table>`;
  document.querySelectorAll('[data-place]').forEach(select=>select.onchange=()=>{
    const p=draft.placements.find(row=>row.employeeId===select.dataset.place),field=select.dataset.field;p[field]=select.value||null;
    if(field==='placementType'&&p.placementType==='founder'){p.departmentId=null;p.teamId=null;}
    if(field==='placementType'&&p.placementType==='department_head')p.teamId=null;
    if(field==='departmentId')p.teamId=null;
    if(field==='teamId'){const team=draft.teams.find(t=>t.id===p.teamId);p.departmentId=team?.departmentId||p.departmentId;}
    renderPlan();
  });
}
async function savePlan() {
  const draft=state.planDraft;if(!draft)return;
  draft.reason=$('planReason').value.trim();$('planError').textContent='';$('planSave').disabled=true;
  try {
    const snapshot=structuredClone(draft),version=state.planVersion;
    const summary=planChangeSummary(state.structure,snapshot);
    if(!summary.length){$('planError').textContent='组织方案没有变化。';return;}
    if(!await askConfirmation(summary.join('\n'),{title:'核对组织调整',confirmText:'确认生效'}))return;
    if(state.planDraft!==draft||state.planVersion!==version||JSON.stringify(draft)!==JSON.stringify(snapshot)){
      $('planError').textContent='方案已变化，请重新核对。';return;
    }
    await api('POST','/api/v1/admin/organization-plans',snapshot,{key:newKey(),ifMatch:'"'+version+'"'});
    state.planDraft=null;
    await refreshAfterSave('组织方案','planReadAgain');
  }catch(error){$('planError').textContent=safeAdminMessage(error)+(error.details?.blockers?'：'+error.details.blockers.map(organizationIssueMessage).join('；'):'');}
  finally{$('planSave').disabled=false;}
}
async function refreshAfterSave(label,retryId) {
  const epoch=state.epoch||0,button=$(retryId);
  const plan=retryId==='planReadAgain';
  const saved=label+'已保存，但刷新失败。';
  button.disabled=true;
  if(plan)$('planEditor').hidden=true;
  const refreshed=await reloadAll({reportErrors:false});
  button.disabled=false;
  if(epoch!==(state.epoch||0)){
    if(state.sessionFailureEpoch===epoch&&!state.token)
      $('loginSaveStatus').textContent=saved+'请重新登录后查看。';
    return;
  }
  if(plan){
    $('planEditor').hidden=!refreshed;
    $('planRefreshRecovery').hidden=refreshed;
    $('planRefreshStatus').textContent=refreshed?'':saved;
  }else{
    state.employeeRefreshAfterSave=!refreshed;
  }
  ok(refreshed?label+'已保存并刷新':saved+'请点击“'+button.textContent+'”重试。');
}
function planChangeSummary(source,draft) {
  const lines=[],names=new Map((state.allEmployees||[]).map(e=>[e.id,e.displayName]));
  const unitName=(kind,id,scope)=>id?(scope[kind].find(u=>u.id===id)?.name||id):'无';
  const compareUnits=(kind,label)=>{
    const old=new Map(source[kind].map(u=>[u.id,u]));const next=new Map(draft[kind].map(u=>[u.id,u]));
    let count=0;
    for(const id of new Set([...old.keys(),...next.keys()])){
      const before=old.get(id),after=next.get(id);
      if(!before||!after||before.name!==after.name||(kind==='teams'&&before.departmentId!==after.departmentId)){
        count++;
        lines.push(`${label}：${before?before.name:'新增'} → ${after?after.name:'删除'}${kind==='teams'&&before&&after&&before.departmentId!==after.departmentId?`（所属部门 ${unitName('departments',before.departmentId,source)} → ${unitName('departments',after.departmentId,draft)}）`:''}`);
      }
    }
    return count;
  };
  const departments=compareUnits('departments','部门'),teams=compareUnits('teams','团队');
  const managerFor=(scope,person)=>{
    if(!person||person.placementType==='founder')return null;
    if(person.placementType==='department_head')return scope.organization?.founderEmployeeId||source.organization.founderEmployeeId;
    const type=person.placementType==='team_head'?'department_head':'team_head';
    const field=type==='team_head'?'teamId':'departmentId';
    return scope.placements.find(p=>p.placementType===type&&p[field]===person[field])?.employeeId||null;
  };
  const old=new Map(source.placements.map(p=>[p.employeeId,p]));let transfers=0,managers=0;
  for(const p of draft.placements){
    const before=old.get(p.employeeId),person=names.get(p.employeeId)||p.employeeId;
    if(!before||before.departmentId!==p.departmentId||before.teamId!==p.teamId||before.positionId!==p.positionId){
      transfers++;
      lines.push(`调动 ${person}：${before?`${unitName('departments',before.departmentId,source)} / ${unitName('teams',before.teamId,source)} / ${unitName('positions',before.positionId,source)}`:'无'} → ${unitName('departments',p.departmentId,draft)} / ${unitName('teams',p.teamId,draft)} / ${unitName('positions',p.positionId,source)}`);
    }
    if(!before||before.placementType!==p.placementType)lines.push(`组织身份 ${person}：${before?.placementType?PLACEMENT_LABELS[before.placementType]||before.placementType:'无'} → ${PLACEMENT_LABELS[p.placementType]||p.placementType}`);
    const oldManager=managerFor(source,before),newManager=managerFor(draft,p);
    if(oldManager!==newManager){managers++;lines.push(`直属主管 ${person}：${oldManager?names.get(oldManager)||oldManager:'无'} → ${newManager?names.get(newManager)||newManager:'无'}`);}
  }
  if(!lines.length)return [];
  return [`原因：${draft.reason||'未填写'}`,`变更数量：部门 ${departments}，团队 ${teams}，调动 ${transfers}，主管 ${managers}`, ...lines];
}
async function loadAdminAccount() {
  if(state.user?.mustChangePassword)return;
  try{const account=(await api('GET','/api/v1/admin/account')).body;state.adminAccount=account;$('adminAccountName').value=account.accountName;$('adminDisplayName').value=account.displayName;}
  catch(error){$('adminAccountError').textContent=safeAdminMessage(error);}
}
$('planReload').onclick=async()=>{if(await askConfirmation('放弃全部未保存调整？',{title:'放弃调整',confirmText:'放弃调整'})){state.planDraft=null;await reloadAll();}};
$('planReadAgain').onclick=()=>refreshAfterSave('组织方案','planReadAgain');
$('planSave').onclick=savePlan;

$('positionCreate').onclick = async () => {
  const name=$('positionName').value.trim();
  if(!name){await fail('请填写职位名称');if(state.activeTab==='positions')$('positionName').focus();return;}
  $('positionCreate').disabled=true;
  try { await api('POST', '/api/v1/admin/positions', { name }, { key: newKey() }); $('positionName').value = ''; ok('职位已创建'); await reloadAll(); }
  catch (error) { fail(error); }
  finally { $('positionCreate').disabled=false; }
};
