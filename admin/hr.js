/* HR onboarding and contract recognition */
const CONTRACT_SUPPLEMENTS = [
  ['workContent','工作内容'],['workLocation','工作地点'],['probationPeriod','试用期'],
  ['probationSalary','试用期工资'],['regularSalary','正式工资'],['salaryStructure','工资构成'],
  ['payDay','发薪日期'],['workingHours','工时制度'],['leaveArrangement','休息休假'],
  ['socialInsurance','社会保险'],['benefits','福利待遇'],['laborProtection','劳动保护'],
  ['otherTerms','其他约定'],['signingDate','签署日期']
];
const RECOGNITION_LABELS = {employeeName:'姓名',idCardNo:'身份证号',loginPhone:'登录手机号',actualHireDate:'实际入职日',
  contractCode:'合同编号',contractStartDate:'合同开始日',contractEndDate:'合同截止日',...Object.fromEntries(CONTRACT_SUPPLEMENTS.map(([key,label])=>[key,label]))};
const ONBOARDING_RECOGNITION_IDS = {employeeName:'oDisplayName',idCardNo:'oIdCard',loginPhone:'oPhone',actualHireDate:'oHireDate',
  contractCode:'oContractCode',contractStartDate:'oContractStart',contractEndDate:'oContractEnd',
  ...Object.fromEntries(CONTRACT_SUPPLEMENTS.map(([key])=>[key,'o'+key[0].toUpperCase()+key.slice(1)]))};
const HR_CONTRACT_RECOGNITION_IDS = {contractCode:'hrContractCode',contractStartDate:'hrContractStart',contractEndDate:'hrContractEnd',
  ...Object.fromEntries(CONTRACT_SUPPLEMENTS.map(([key])=>[key,'hr'+key[0].toUpperCase()+key.slice(1)]))};
function clearRecognitionValues(preview) {
  if (!preview || !preview.filled) return;
  for (const [id,value] of Object.entries(preview.filled)) if ($(id) && $(id).value===value) $(id).value='';
}
function recognitionValues(mapping) {
  return Object.fromEntries(Object.entries(mapping).map(([key,id])=>[key, $(id).value.trim()]));
}
function fillRecognition(recognized, mapping) {
  const conflicts=[];
  const filled={};
  for (const [key,id] of Object.entries(mapping)) {
    const value=String(recognized[key] || '').trim();
    if (!value) continue;
    const control=$(id);
    if (!control) continue;
    if (!control.value.trim()) { control.value=value; filled[id]=value; }
    else if (control.value.trim()!==value) conflicts.push(RECOGNITION_LABELS[key]||key);
  }
  return {conflicts,filled};
}
function onboardingTeamOptions() {
  if(!state.structure)return;
  const department=$('oDepartment').value;
  syncSelect($('oTeam'),state.structure.teams.filter(team=>!department||team.departmentId===department),'请选择团队');
}
function toggleOnboardingPlacement() {
  const placement=$('oPlacement').value,founder=placement==='founder',departmentHead=placement==='department_head';
  $('oDepartment').disabled=founder;$('oTeam').disabled=founder||departmentHead;
  if(founder)$('oDepartment').value='';
  if(founder||departmentHead)$('oTeam').value='';
}
function renderOnboardingOptions() {
  if(!state.structure)return;
  syncSelect($('oDepartment'),state.structure.departments,'请选择部门');
  syncSelect($('oPosition'),state.structure.positions,'请选择展示职位');
  const choice=$('oPlacement');
  choice.querySelector('option[value="founder"]')?.remove();
  if(!state.structure.organization.founderEmployeeId){
    const option=document.createElement('option');option.value='founder';option.textContent='创始人（公司尚未设置）';choice.appendChild(option);
  }
  onboardingTeamOptions();toggleOnboardingPlacement();
}
function onboardingMode() {
  return state.sessionPurpose === 'hr' ? 'hr' : ($('oMode').value || '');
}
function onboardingPath(suffix) {
  const mode = onboardingMode();
  if (mode === 'hr') return '/hr/onboarding' + suffix;
  if (mode === 'founder') return '/admin/hr-onboarding/founder' + suffix;
  return '/admin/hr-onboarding/first-hr' + suffix;
}
function onboardingPreviewPath() {
  return onboardingMode() === 'hr' ? '/hr/onboarding/preview' : '/admin/hr-onboarding/preview';
}
function templatePath() {
  const mode = onboardingMode();
  if (mode === 'hr') return '/hr/onboarding/template';
  return '/admin/hr-onboarding/template';
}
async function multipartPost(path, form, options = {}) {
  const headers = { Authorization: 'Bearer ' + state.token };
  if (options.key) headers['Idempotency-Key'] = options.key;
  if (options.ifMatch) headers['If-Match'] = options.ifMatch;
  const epoch = state.epoch || 0;
  const response = await fetch('/api/v1' + path, { method: 'POST', headers, body: form });
  const text = await response.text();
  const payload = text ? JSON.parse(text) : {};
  if (!response.ok) {
    const error = Object.assign(new Error(payload.message || '请求失败'), {
      status: response.status, code: payload.code, message: payload.message, details: payload, epoch
    });
    if (response.status === 401 || (response.status === 403 && state.sessionPurpose === 'hr')) exitAdminSession(error);
    throw error;
  }
  return { body: payload, headers: response.headers };
}
async function downloadTemplate() {
  try {
    const response = await fetch('/api/v1' + templatePath(), { headers: { Authorization: 'Bearer ' + state.token } });
    if (!response.ok) throw new Error('模板下载失败');
    const blob = await response.blob();
    const url = URL.createObjectURL(blob);
    const z = document.createElement('a');
    z.href = url; z.download = '劳动合同模板-v2.docx'; z.click(); URL.revokeObjectURL(url);
  } catch (error) { fail(error); }
}
let onboardingPreviewSequence = 0;
function resetOnboardingContract() {
  $('oContractFile').value = '';
  $('oContractCode').value = '';
  $('oContractStart').value = '';
  $('oContractEnd').value = '';
  for (const [key] of CONTRACT_SUPPLEMENTS) $(ONBOARDING_RECOGNITION_IDS[key]).value = '';
  $('oContractSigned').checked = false;
  state.onboardingPreview = null;
  $('oContractStatus').textContent = '请选择合同 DOCX 或已签扫描 PDF，识别后核对字段。';
}
function resetOnboardingForm() {
  onboardingPreviewSequence++;
  $('oDisplayName').value = ''; $('oPhone').value = ''; $('oIdCard').value = ''; $('oHireDate').value = '';
  $('oPlacement').value = 'employee'; $('oDepartment').value = ''; $('oTeam').value = ''; $('oPosition').value = '';
  $('oMode').innerHTML = ''; $('oMode').hidden = true; $('oModeLabel').hidden = true;
  resetOnboardingContract();
  $('onboardingError').textContent = '';
  clearEmployeeFieldErrors('o');
  $('onboardingSave').disabled = false;
}
function closeOnboarding() {
  resetOnboardingForm();
  $('onboardingDialog').close();
}
function ensureFounderPlacement() {
  const select = $('oPlacement');
  if (!select.querySelector('option[value="founder"]')) {
    const option = document.createElement('option');
    option.value = 'founder'; option.textContent = '创始人（初始化）';
    select.appendChild(option);
  }
}
function syncOnboardingMode() {
  const founder = onboardingMode() === 'founder';
  const select = $('oPlacement');
  if (founder) {
    ensureFounderPlacement();
    select.value = 'founder';
  } else {
    select.querySelector('option[value="founder"]')?.remove();
    if (!['employee','team_head','department_head'].includes(select.value)) select.value = 'employee';
  }
  toggleOnboardingPlacement();
}
async function openOnboarding() {
  if (!state.structure) return;
  resetOnboardingForm();
  if (state.sessionPurpose === 'hr') {
    $('oMode').hidden = true; $('oModeLabel').hidden = true; $('oMode').innerHTML = '';
  } else {
    try {
      state.onboardingContext = (await api('GET', '/api/v1/admin/hr-onboarding/context')).body;
      const modes = [];
      if (!state.onboardingContext.hasEffectiveHr) modes.push(['first-hr', '首位人事入职']);
      if (!state.onboardingContext.hasFounder && state.onboardingContext.activeEmployees === 0) modes.push(['founder', '创始人初始化']);
      if (!modes.length) {
        showMessageDialog({ title: '当前不能办理入职', message: '公司已有有效授权人事。管理员只能通过“人事访问”给现有员工授权，日常入职请由人事办理。', mode: 'notice' });
        return;
      }
      $('oMode').innerHTML = modes.map(([value, label]) => `<option value="${esc(value)}">${esc(label)}</option>`).join('');
      $('oMode').hidden = false; $('oModeLabel').hidden = false;
    } catch (error) { fail(error); return; }
  }
  renderOnboardingOptions(); syncOnboardingMode();
  $('onboardingDialog').showModal(); $('oDisplayName').focus();
}
async function previewOnboardingContract() {
  const file = $('oContractFile').files && $('oContractFile').files[0];
  if (!file) { $('oContractStatus').textContent = '请先选择合同 DOCX 或 PDF。'; return; }
  const form = new FormData(); form.append('file', file);
  const sequence = ++onboardingPreviewSequence;
  $('oContractStatus').textContent = '正在读取合同字段…';
  try {
    const result = (await multipartPost(onboardingPreviewPath(), form)).body;
    if (sequence !== onboardingPreviewSequence || !$('onboardingDialog').open) return;
    clearRecognitionValues(state.onboardingPreview);
    const recognized = result.fields || {};
    const { conflicts, filled } = fillRecognition(recognized, ONBOARDING_RECOGNITION_IDS);
    state.onboardingPreview = { fields: recognized, mediaType: result.mediaType, sha256: result.sha256, filled };
    $('oContractStatus').textContent = conflicts.length
      ? '识别结果与已填写内容不一致：' + conflicts.join('、') + '，请核对后重新选择文件或修正。'
      : '合同字段已识别，请核对员工资料、日期、补充条款和签署文件。';
  } catch (error) {
    if (sequence !== onboardingPreviewSequence) return;
    $('oContractStatus').textContent = safeAdminMessage(error);
  }
}
async function submitOnboarding() {
  const placementType = onboardingMode() === 'founder' ? 'founder' : $('oPlacement').value;
  const payload = {
    displayName: $('oDisplayName').value.trim(), phone: $('oPhone').value.trim(), idCardNo: $('oIdCard').value.trim(),
    hireDate: $('oHireDate').value || null, placementType,
    departmentId: placementType === 'founder' ? null : ($('oDepartment').value || null),
    teamId: (placementType === 'founder' || placementType === 'department_head') ? null : ($('oTeam').value || null),
    positionId: $('oPosition').value || null,
    contractCode: $('oContractCode').value.trim(), startDate: $('oContractStart').value || null,
    endDate: $('oContractEnd').value || null, signedConfirmed: $('oContractSigned').checked
  };
  for (const [key] of CONTRACT_SUPPLEMENTS) {
    const value=$('o'+key[0].toUpperCase()+key.slice(1)).value.trim();
    payload[key]=value || null;
  }
  clearEmployeeFieldErrors('o');
  const nameError = employeeNameFieldError(payload.displayName);
  const phoneError = employeePhoneFieldError(payload.phone);
  setFieldFeedback('oDisplayName', 'oDisplayNameError', nameError);
  setFieldFeedback('oPhone', 'oPhoneError', phoneError);
  if (nameError || phoneError) return;
  if (!payload.idCardNo) return $('onboardingError').textContent = '请填写身份证号';
  if (!payload.positionId) return $('onboardingError').textContent = '请选择展示职位';
  if (!payload.contractCode || !payload.startDate) return $('onboardingError').textContent = '请填写合同编号和开始日期';
  if (!$('oContractFile').files || !$('oContractFile').files[0]) return $('onboardingError').textContent = '请选择已签劳动合同 DOCX 或 PDF';
  if (!payload.signedConfirmed) return $('onboardingError').textContent = '请确认劳动合同已签署并核对资料';
  if (placementType !== 'founder') {
    if (!payload.departmentId) return $('onboardingError').textContent = '请选择部门';
    if (placementType !== 'department_head' && !payload.teamId) return $('onboardingError').textContent = '请选择团队';
  }
  const form = new FormData();
  form.append('payload', new Blob([JSON.stringify(payload)], { type: 'application/json' }));
  form.append('file', $('oContractFile').files[0]);
  const epoch = state.epoch || 0;
  $('onboardingSave').disabled = true;
  try {
    const result = (await multipartPost(onboardingPath(''), form, { key: newKey() })).body;
    closeOnboarding();
    if (state.sessionPurpose === 'hr') await reloadHrPersonnel();
    else { clearEmployeeFilters(); await reloadAll(); }
    if (result.initialPassword) showEmployeePasswords([{ name: payload.displayName, password: result.initialPassword }]);
    ok('入职完成，员工账号、组织位置和签署合同已生效');
  } catch (error) {
    if (epoch !== (state.epoch || 0)) return;
    $('onboardingError').textContent = safeAdminMessage(error) + (error.code === 'ORGANIZATION_PLAN_REQUIRED' ? ' 已填写的员工资料保留，可修改后重试。' : '');
  } finally { $('onboardingSave').disabled = false; }
}

$('employeeNew').onclick=openOnboarding;
$('onboardingSave').onclick=submitOnboarding;
$('onboardingCancel').onclick=closeOnboarding;
$('onboardingDialog').addEventListener('cancel',event=>{event.preventDefault();closeOnboarding();});
$('oDepartment').onchange=()=>{onboardingTeamOptions();};
$('oPlacement').onchange=toggleOnboardingPlacement;
$('oMode').onchange=syncOnboardingMode;
$('oContractTemplate').onclick=downloadTemplate;
$('oContractPreview').onclick=previewOnboardingContract;
$('oContractFile').onchange=()=>{
  onboardingPreviewSequence++;
  const hadPreview=!!state.onboardingPreview;
  if(hadPreview){clearRecognitionValues(state.onboardingPreview);state.onboardingPreview=null;$('oContractSigned').checked=false;}
  $('oContractStatus').textContent=hadPreview?'已更换合同文件，旧识别结果已清除，请重新识别并核对。':'已选择文件，请识别并核对合同字段。';
};

/* HR archive, contracts, expiry, notifications and access */
let hrLoadTimer=null,hrLoadSequence=0;
function invalidateHrSearch() {
  hrLoadSequence++;clearTimeout(hrLoadTimer);
  state.hrEmployees=[];$('hrRows').innerHTML='';
  $('hrHint').className='muted';$('hrHint').textContent='正在搜索…';
}
function scheduleHrLoad() { invalidateHrSearch();hrLoadTimer=setTimeout(loadHrEmployees,300); }
async function reloadHrPersonnel() {
  try {
    state.structure=(await api('GET','/api/v1/admin/organization-plans')).body;
    renderHrFilters();
    await loadHrEmployees();
  } catch(error) {fail(error);}
}
function renderHrFilters() {
  if(!state.structure)return;
  for(const prefix of ['hr','hrAccess']) {
    syncSelect($(prefix+'Department'),state.structure.departments,'全部部门');
    const department=$(prefix+'Department').value;
    syncSelect($(prefix+'Team'),state.structure.teams.filter(t=>!department||t.departmentId===department),'全部团队');
    syncSelect($(prefix+'Position'),state.structure.positions,'全部职位');
  }
}
function hrSearchBody() {
  const body={};
  const q=$('hrQuery').value.trim();if(q)body.q=q;
  for(const [id,key] of [['hrDepartment','departmentId'],['hrTeam','teamId'],['hrPlacement','placementType'],['hrActive','active'],['hrPosition','positionId']])
    if($(id).value)body[key]=$(id).value;
  return body;
}
async function loadHrEmployees() {
  const sequence=++hrLoadSequence,epoch=state.epoch||0,token=state.token;
  try {
    const result=(await api('POST','/api/v1/admin/employees/search',hrSearchBody())).body;
    if(sequence!==hrLoadSequence||epoch!==(state.epoch||0)||token!==state.token)return false;
    state.hrEmployees=result.items||[];
    $('hrHint').className='muted';
    $('hrHint').textContent='共 '+(result.total||0)+' 位员工';
    renderHrEmployees();
    return true;
  } catch(error) {
    if(sequence!==hrLoadSequence||epoch!==(state.epoch||0)||token!==state.token)return false;
    $('hrHint').className='error';
    $('hrHint').textContent='搜索失败，请重试。'+safeAdminMessage(error);
    return false;
  }
}
function renderHrEmployees() {
  const sequence=hrLoadSequence,epoch=state.epoch||0,token=state.token;
  $('hrRows').innerHTML=state.hrEmployees.map(e=>`<tr>
    <td>${esc(e.displayName)}</td>
    <td>${esc([e.departmentName,e.teamName].filter(Boolean).join(' / ')||'未设置')}</td>
    <td>${esc(e.positionName||'未设置')}</td>
    <td>${esc(e.hireDate||'未设置')}</td>
    <td>${e.active?'在任':'已离职'}</td>
    <td><button class="ghost" data-hr-open="${esc(e.id)}">查看档案</button>${e.active?`<button class="ghost" data-hr-offboard="${esc(e.id)}">办理离职</button>`:''}</td></tr>`).join('');
  document.querySelectorAll('[data-hr-open]').forEach(button=>button.onclick=()=>{if(sequence===hrLoadSequence&&epoch===(state.epoch||0)&&token===state.token)openHrEmployee(button.dataset.hrOpen);});
  document.querySelectorAll('[data-hr-offboard]').forEach(button=>button.onclick=()=>{if(sequence===hrLoadSequence&&epoch===(state.epoch||0)&&token===state.token)openOffboarding(button.dataset.hrOffboard);});
}
function hrContractFields() {
  // Duties are compared with the saved profile value separately.
  return $('tab-hr-employee').querySelectorAll('input,select,textarea:not(#hrDuties)');
}
async function openHrEmployee(id,instance) {
  resetContractDraft();
  const sequence=++hrDetailSequence,epoch=state.epoch||0;
  const view=instance===undefined?++hrDetailInstance:instance;
  try {
    const [profileResult,contractResult]=await Promise.all([
      api('GET','/api/v1/hr/employees/'+id),
      api('GET','/api/v1/hr/employees/'+id+'/contracts'),
    ]);
    if(sequence!==hrDetailSequence||view!==hrDetailInstance||epoch!==(state.epoch||0))return;
    const profile=profileResult.body,contracts=contractResult.body.items||[];
    for (const field of hrContractFields()) editedInputs.delete(field.id);
    state.hrEmployeeId=id;
    state.hrEmployee=profile;
    state.hrContracts=contracts;
    $('hrEmployeeTitle').textContent=state.hrEmployee.displayName+' · 人事档案';
    $('hrEmployeeBody').innerHTML=`<div class="card">
      <div><strong>${esc(state.hrEmployee.displayName)}</strong> · ${state.hrEmployee.active?'在任':'已离职'}</div>
      <p class="muted">部门：${esc(state.hrEmployee.departmentName||'未设置')} ｜ 团队：${esc(state.hrEmployee.teamName||'未设置')} ｜ 职位：${esc(state.hrEmployee.positionName||'未设置')} ｜ 入职日期：${esc(state.hrEmployee.hireDate||'未设置')}</p>
      </div>`;
    $('hrDuties').value=state.hrEmployee.duties||'';
    $('hrDutiesError').textContent='';
    resetContractDraft();
    renderHrContracts();
    selectTab('hr-employee',null);
  } catch(error) {
    if(sequence!==hrDetailSequence||view!==hrDetailInstance||epoch!==(state.epoch||0))return;
    fail(error);
  }
}
let contractDraft=null;
function resetContractDraft(){
  contractDraft=null;
  state.hrContractPreview=null;
  $('hrContractForm').hidden=true;
  for(const field of hrContractFields()){
    editedInputs.delete(field.id);
    if(field.type==='checkbox')field.checked=false;
    else field.value='';
  }
  for(const id of ['hrContractStatus','hrContractError','hrContractParent','hrContractGap'])$(id).textContent='';
  for(const id of ['contractCorrectionDialog','contractMaterialDialog']){
    const dialog=$(id);
    if(dialog.open)dialog.close();
    for(const field of dialog.querySelectorAll('input,textarea'))field.value='';
  }
  $('contractMaterialReplaces').replaceChildren();
  $('hrContractStart').removeAttribute('min');
  $('hrContractCreate').disabled=false;
}
function futureTerms(c){
  return (c.futureTerms||[]).map(t=>t.effectiveDate+' 生效：'+(t.terminationDate?'终止':t.endDate?'至 '+t.endDate:'无固定期限')).join('；');
}
function updateGap(){
  const min=contractDraft?.parent?.renewalStart,start=$('hrContractStart').value;
  const days=(Date.parse(start)-Date.parse(min))/86400000;
  $('hrContractGap').textContent=!min||!start?'':days<0?'期限重叠，请核对开始日':days?'空档 '+days+' 天':'连续续签';
}
function beginContract(parent){
  resetContractDraft();
  contractDraft={employee:state.hrEmployeeId,parent};
  $('hrContractForm').hidden=false;
  $('hrContractTitle').textContent=parent?'办理续签':'补录劳动合同';
  if(parent){
    $('hrContractParent').textContent='续签自 '+parent.contractCode+'（'+parent.startDate+' 至 '+parent.effectiveEndDate+'），建议 '+parent.renewalStart+' 接续。'+futureTerms(parent);
    $('hrContractStart').min=$('hrContractStart').value=parent.renewalStart;
    updateGap();
  }
  $('hrContractForm').scrollIntoView({block:'start'});
}
$('hrContractCancel').onclick=resetContractDraft;
$('hrContractStart').oninput=updateGap;
const CONTRACT_MATERIAL_LABELS = {signed_contract:'签署原件',legacy_attachment:'历史附件',correction:'补正材料',amendment:'变更协议',termination:'解除/终止材料'};
const CONTRACT_EVENT_LABELS = {registration_correction:'登记更正',term_amendment:'期限变更',termination:'解除/终止',attachment_correction:'附件补正'};
function renderHrContracts() {
  const all=state.hrContracts;
  const card=c=>{
    const left=c.daysLeft;
    return `<div class="card">
      <div><strong>${esc(c.contractCode)}</strong> ｜ ${esc(c.startDate)} 至 ${esc(c.effectiveEndDate||'无固定期限')}</div>
      <p>${esc(c.status)} ${c.expiring?'· 即将到期':''} ${left==null?'':left<0?'逾期 '+(-left)+' 天':'剩余 '+left+' 天'} ${esc(c.continuity||'')}</p>
      ${(c.conflicts||[]).map(w=>`<p class="error">${esc(w)}</p>`).join('')}
      ${c.previousSummary?`<p>续签自 ${esc(c.previousSummary)}</p>`:''}
      ${(c.nextSummaries||[]).map(n=>`<p>下一期 ${esc(n)}</p>`).join('')}
      <div class="muted">${esc(futureTerms(c))}</div>
      ${c.renewalStart?`<button class="primary" data-renew="${esc(c.id)}">办理续签</button>`:''}
      ${c.attachments?.length?'':'<p class="error">缺少归档材料，请补正</p>'}
      <details><summary>条款、材料与记录</summary>
      <div class="muted">补充条款：</div>
      <div class="grid2">${CONTRACT_SUPPLEMENTS.map(([key,label])=>`<div><strong>${esc(label)}：</strong>${esc(c.supplements&&c.supplements[key]!=null&&c.supplements[key]!==''?c.supplements[key]:'未设置')}</div>`).join('')}</div>
      <div class="muted">材料：</div>
      ${(c.attachments||[]).map(a=>`<div class="row"><span>${esc(CONTRACT_MATERIAL_LABELS[a.materialType]||a.materialType||'附件')}：${esc(a.fileName)}（${Math.ceil((a.byteSize||0)/1024)} KiB）${a.effectiveDate?'，生效 '+esc(a.effectiveDate):''}</span><button class="ghost" data-hr-download="${esc(a.id)}" data-hr-file="${esc(a.fileName)}">下载</button></div>`).join('')||'<p class="muted">暂无材料。</p>'}
      ${(c.events||[]).length?`<div class="muted">历史：${(c.events||[]).map(e=>esc(`${CONTRACT_EVENT_LABELS[e.eventType]||e.eventType}（${e.reason}，${e.effectiveDate||e.createdAt}）`)).join('；')}</div>`:''}
      </details><details><summary>更多</summary><div class="row">
        <button class="ghost" data-hr-correction="${esc(c.id)}">登记更正</button>
        ${[['correction','附件补正'],...(c.canAmend?[['amendment','变更协议']]:[]),...(c.canTerminate?[['termination','解除或终止']]:[])].map(([type,label])=>`<button class="ghost" data-hr-material="${esc(c.id)}" data-type="${type}">${label}</button>`).join('')}
      </div></details>
    </div>`;};
  const current=all.filter(c=>c.status==='生效中');
  const upcoming=all.filter(c=>c.status==='待生效');
  const recent=!current.length&&all.find(c=>c.renewalStart);
  const history=all.filter(c=>!current.includes(c)&&!upcoming.includes(c)&&c!==recent).reverse();
  $('hrContracts').innerHTML=(!all.length&&state.hrEmployee.active?'<button id="registerContract" class="primary">补录劳动合同</button>':'')+
    (current.length?(current.length>1?'<h4>期限冲突，待核对</h4>':'<h4>当前合同</h4>')+current.map(card).join(''):'<p>暂无生效合同</p>')+
    (recent?'<h4>最近到期</h4>'+card(recent):'')+
    (upcoming.length?'<h4>待生效</h4>'+upcoming.map(card).join(''):'')+
    (history.length?`<details><summary>历史合同（${history.length}）</summary>${history.map(card).join('')}</details>`:'');
  if($('registerContract'))$('registerContract').onclick=()=>beginContract(null);
  document.querySelectorAll('[data-renew]').forEach(b=>b.onclick=()=>beginContract(all.find(c=>c.id===b.dataset.renew)));
  document.querySelectorAll('[data-hr-download]').forEach(button=>button.onclick=()=>downloadHrAttachment(button.dataset.hrDownload,button.dataset.hrFile));
  document.querySelectorAll('[data-hr-correction]').forEach(button=>button.onclick=()=>openContractCorrection(button.dataset.hrCorrection));
  document.querySelectorAll('[data-hr-material]').forEach(button=>button.onclick=()=>openContractMaterial(button.dataset.hrMaterial,button.dataset.type));
}
async function saveHrDuties() {
  const employee=state.hrEmployee,id=state.hrEmployeeId;
  if(!employee||!id)return;
  const instance=hrDetailInstance,epoch=state.epoch||0,version=employee.profileRowVersion;
  const body={duties:$('hrDuties').value};
  try {
    await api('PATCH','/api/v1/hr/employees/'+id,body,{key:newKey(),ifMatch:'"'+version+'"'});
    if(!hrDetailIsCurrent(instance,epoch,id))return;
    ok('工作职责说明已保存');
    await openHrEmployee(id,instance);
  } catch(error) {
    if(hrDetailIsCurrent(instance,epoch,id))$('hrDutiesError').textContent=safeAdminMessage(error);
  }
}
async function previewHrContract() {
  const draft=contractDraft;
  if(!draft)return;
  const ticket=Symbol();
  draft.ticket=ticket;
  const current=()=>contractDraft===draft&&draft.ticket===ticket;
  const file=$('hrContractFile').files&&$('hrContractFile').files[0];
  if(!file){$('hrContractStatus').textContent='请先选择合同 DOCX 或 PDF。';return;}
  const form=new FormData();form.append('file',file);
  $('hrContractStatus').textContent='正在读取合同字段…';
  try{
    const result=(await multipartPost('/hr/contracts/preview',form)).body;
    if(!current())return;
    clearRecognitionValues(state.hrContractPreview);
    const {conflicts,filled}=fillRecognition(result.fields||{},HR_CONTRACT_RECOGNITION_IDS);
    state.hrContractPreview={fields:result.fields||{},mediaType:result.mediaType,sha256:result.sha256,filled};
    updateGap();
    $('hrContractSigned').checked=false;
    $('hrContractStatus').textContent=conflicts.length
      ? '识别结果与已填写内容不一致：'+conflicts.join('、')+'，请核对后重新选择文件或修正。'
      : result.mediaType==='application/pdf'?'请按扫描件手动核对编号、期限和补充条款。':'合同字段及补充条款已识别，请核对后归档。';
  }catch(error){if(current())$('hrContractStatus').textContent=safeAdminMessage(error);}
}
async function createHrContract() {
  const id=state.hrEmployeeId;
  const draft=contractDraft;
  if(!state.hrEmployee||draft?.employee!==id||!id)return;
  const instance=hrDetailInstance,epoch=state.epoch||0;
  $('hrContractError').textContent='';
  const code=$('hrContractCode').value.trim(), start=$('hrContractStart').value, end=$('hrContractEnd').value;
  if(!code||!start){$('hrContractError').textContent='请填写合同标识和开始日期。';return;}
  if(draft.parent && start<draft.parent.renewalStart)return $('hrContractError').textContent='期限重叠，请核对开始日';
  if(end && end<start)return $('hrContractError').textContent='截止日期不能早于开始日期';
  if(!$('hrContractSigned').checked){$('hrContractError').textContent='请确认已核对并归档双方签署的 DOCX/PDF。';return;}
  if(!$('hrContractFile').files||!$('hrContractFile').files[0]){$('hrContractError').textContent='请选择已签劳动合同 DOCX 或 PDF。';return;}
  const preview=state.hrContractPreview;
  if(preview && preview.mediaType!=='application/pdf'){
    const normalize=value=>String(value||'').trim().replace(/\s+/g,' ');
    const conflicts=Object.entries(HR_CONTRACT_RECOGNITION_IDS)
      .filter(([key,field])=>normalize(preview.fields[key]) &&
        normalize(preview.fields[key])!==normalize($(field).value))
      .map(([key])=>RECOGNITION_LABELS[key]);
    if(conflicts.length){
      $('hrContractError').textContent='与签署件不一致：'+conflicts.join('、')+'，请按原件修正或重新选择文件。';
      return;
    }
    $('hrContractStatus').textContent='已核对识别字段。';
  }
  const payload={contractCode:code,startDate:start,endDate:end||null,renewalOfContractId:draft.parent?.id||null,renewalOfRowVersion:draft.parent?.rowVersion,signedConfirmed:true,
    ...Object.fromEntries(CONTRACT_SUPPLEMENTS.map(([key])=>[key,$(HR_CONTRACT_RECOGNITION_IDS[key]).value.trim()||null]))};
  const form=new FormData();form.append('payload',new Blob([JSON.stringify(payload)],{type:'application/json'}));form.append('file',$('hrContractFile').files[0]);
  $('hrContractCreate').disabled=true;
  try {
    await multipartPost('/hr/employees/'+id+'/contracts',form,{key:newKey()});
    if(!hrDetailIsCurrent(instance,epoch,id))return;
    if(draft!==contractDraft)return;
    resetContractDraft();
    ok('合同与签署文件已归档');
    await openHrEmployee(id,instance);
  } catch(error) {
    if(draft===contractDraft&&hrDetailIsCurrent(instance,epoch,id))$('hrContractError').textContent=safeAdminMessage(error);
  } finally {if(draft===contractDraft)$('hrContractCreate').disabled=false;}
}
function openContractCorrection(contractId) {
  const contract=state.hrContracts.find(c=>c.id===contractId);if(!contract)return;
  $('contractCorrectionId').value=contractId;
  $('contractCorrectionReason').value='';
  $('contractCorrectionCode').value=contract.contractCode||'';
  $('contractCorrectionStart').value=contract.startDate||'';
  $('contractCorrectionEnd').value=contract.endDate||'';
  $('contractCorrectionError').textContent='';
  $('contractCorrectionDialog').showModal();
}
async function saveContractCorrection() {
  const id=$('contractCorrectionId').value, contract=state.hrContracts.find(c=>c.id===id);
  if(!contract)return;
  const body={reason:$('contractCorrectionReason').value.trim()};
  if(!body.reason)return $('contractCorrectionError').textContent='请填写更正原因。';
  if($('contractCorrectionCode').value.trim()!==contract.contractCode)body.contractCode=$('contractCorrectionCode').value.trim();
  if($('contractCorrectionStart').value!==contract.startDate)body.startDate=$('contractCorrectionStart').value;
  if(($('contractCorrectionEnd').value||null)!==(contract.endDate||null))body.endDate=$('contractCorrectionEnd').value||null;
  if(!body.contractCode&&!body.startDate&&!('endDate' in body))return $('contractCorrectionError').textContent='请至少修改一项登记信息。';
  const instance=hrDetailInstance,epoch=state.epoch||0;
  try {
    await api('POST','/api/v1/hr/contracts/'+id+'/corrections',body,{key:newKey(),ifMatch:'"'+contract.rowVersion+'"'});
    $('contractCorrectionDialog').close();
    if(hrDetailIsCurrent(instance,epoch,state.hrEmployeeId)){ok('合同登记已更正并留痕');await openHrEmployee(state.hrEmployeeId,instance);}
  } catch(error){$('contractCorrectionError').textContent=safeAdminMessage(error);}
}
function openContractMaterial(contractId,type) {
  const contract=state.hrContracts.find(c=>c.id===contractId);if(!contract)return;
  $('contractMaterialId').value=contractId;
  $('contractMaterialType').value=type;
  $('contractMaterialType').disabled=true;
  $('contractMaterialEffective').value='';
  $('contractMaterialReason').value='';
  $('contractMaterialEnd').value='';
  $('contractMaterialOpen').checked=false;
  $('contractMaterialFile').value='';
  $('contractMaterialReplaces').innerHTML='<option value="">不关联</option>'+(contract.attachments||[]).map(a=>`<option value="${esc(a.id)}">${esc(CONTRACT_MATERIAL_LABELS[a.materialType]||a.materialType)} · ${esc(a.fileName)}</option>`).join('');
  $('contractMaterialError').textContent='';
  $('contractMaterialDialog').showModal();
}
async function saveContractMaterial() {
  const id=$('contractMaterialId').value, contract=state.hrContracts.find(c=>c.id===id);
  if(!contract)return;
  const payload={materialType:$('contractMaterialType').value,effectiveDate:$('contractMaterialEffective').value||null,
    reason:$('contractMaterialReason').value.trim(),newEndDate:$('contractMaterialEnd').value||null,
    openEnded:$('contractMaterialOpen').checked,replacesAttachmentId:$('contractMaterialReplaces').value||null};
  if(!payload.reason)return $('contractMaterialError').textContent='请填写材料原因。';
  if(!$('contractMaterialFile').files||!$('contractMaterialFile').files[0])return $('contractMaterialError').textContent='请选择材料 DOCX 或 PDF。';
  if(payload.materialType==='amendment'&&!payload.effectiveDate)return $('contractMaterialError').textContent='变更协议须填写生效日期。';
  if(payload.materialType==='termination'&&!payload.effectiveDate)return $('contractMaterialError').textContent='解除或终止材料须填写生效日期。';
  const form=new FormData();form.append('payload',new Blob([JSON.stringify(payload)],{type:'application/json'}));form.append('file',$('contractMaterialFile').files[0]);
  const instance=hrDetailInstance,epoch=state.epoch||0;
  $('contractMaterialSave').disabled=true;
  try {
    await multipartPost('/hr/contracts/'+id+'/materials',form,{key:newKey(),ifMatch:'"'+contract.rowVersion+'"'});
    $('contractMaterialDialog').close();
    if(hrDetailIsCurrent(instance,epoch,state.hrEmployeeId)){ok('合同材料已归档');await openHrEmployee(state.hrEmployeeId,instance);}
  } catch(error){$('contractMaterialError').textContent=safeAdminMessage(error);}
  finally{$('contractMaterialSave').disabled=false;}
}

async function downloadHrAttachment(id,fileName) {
  try {
    const response=await fetch('/api/v1/hr/attachments/'+id+'/download',{headers:{Authorization:'Bearer '+state.token}});
    if(!response.ok){const text=await response.text();throw new Error(text||'下载失败');}
    const blob=await response.blob();const url=URL.createObjectURL(blob);const a=document.createElement('a');
    a.href=url;a.download=fileName||'contract.pdf';a.click();URL.revokeObjectURL(url);
  } catch(error){fail(error);}
}
let hrExpiryFilter,hrExpirySequence=0;
async function loadHrExpiry(applyFilter=false) {
  const sequence=++hrExpirySequence;
  const daysInput=$('hrExpiryDays');
  if(applyFilter)hrExpiryFilter=daysInput.value;
  const inputValue=daysInput.value;
  loadHrSms();
  try {
    const query=hrExpiryFilter?'?days='+encodeURIComponent(hrExpiryFilter):'';
    const result=(await api('GET','/api/v1/hr/contracts/expiry'+query)).body;
    if(sequence!==hrExpirySequence)return;
    if(!editedInputs.has('hrExpiryDays') && inputValue===daysInput.value)daysInput.value=result.warningDays??'';
    const items=result.items||[];
    $('hrExpiryRows').innerHTML=items.length?items.map(c=>`<tr>
      <td>${esc(c.displayName)}</td><td>${esc(c.contractCode)}</td><td>${esc(c.startDate)}</td><td>${esc(c.effectiveEndDate)}</td>
      <td>${c.expiryStatus==='expired'?'已到期':'即将到期'}</td><td>${c.expiryStatus==='expired'?'已逾期 '+esc(String(Math.abs(c.daysLeft)))+' 天':esc(String(c.daysLeft))+' 天'}</td>
      <td><button class="ghost" data-hr-expiry-open="${esc(c.employeeId)}">查看档案</button></td></tr>`).join(''):'<tr><td colspan="7" class="muted">暂无到期合同。</td></tr>';
    document.querySelectorAll('[data-hr-expiry-open]').forEach(button=>button.onclick=()=>openHrEmployee(button.dataset.hrExpiryOpen));
  } catch(error){if(sequence===hrExpirySequence)fail(error);}
}
async function loadHrSms() {
  const epoch=state.epoch,token=state.token;
  try {
    const r=(await api('GET','/api/v1/hr/contracts/sms')).body;
    if(epoch!==state.epoch||token!==state.token)return;
    const seen=r.gatewayLastSeen&&Date.now()-Date.parse(r.gatewayLastSeen)<90000;
    $('hrSmsStatus').textContent='自动提醒：'+(r.enabled?'已开启':'未开启')+' · 手机网关：'+(seen?'在线':r.gatewayEnabled?'等待手机连接':'未配置')+(r.restrictedRecipients?' · 仅向已确认的号码发送':'');
    const reasons={ready:'可发送',invalid_phone:'手机号缺失或无效',restricted_phone:'号码尚未确认'};
    $('hrSmsPreview').innerHTML=(r.preview||[]).map(c=>`<tr><td>${esc(c.displayName)}</td><td>${esc(c.recipientName)}</td><td>${esc(c.relationship)}</td><td>${esc(c.phone)}</td><td>${esc(c.endDate)}</td><td>${esc(reasons[c.reason]||c.reason)}</td></tr>`).join('')||'<tr><td colspan="6">暂无待提醒合同，或组织关系尚未就绪。</td></tr>';
    const statuses={PENDING:'等待手机发送',SENDING:'手机正在处理',SENT:'运营商已接受',FAILED:'失败或已取消'};
    $('hrSmsRecent').innerHTML=(r.recent||[]).map(c=>`<tr><td>${esc(c.displayName)}</td><td>${esc(c.recipientName)}</td><td>${esc(c.recipient)}</td><td>${esc(statuses[c.status]||c.status)}</td><td>${esc(c.resultDetail||'—')}</td></tr>`).join('')||'<tr><td colspan="5">暂无短信记录。</td></tr>';
  }catch(error){if(!error.stale&&epoch===state.epoch&&token===state.token)$('hrSmsStatus').textContent=error.message;}
}
function reminderReview(preview,channel,readyLabel) {
  const rows=preview.scope.map(row=>
    `${row.displayName} · ${row.contractCode} · ${row.endDate} → ${row.recipientName}（${row.relationship}，${row.ready?readyLabel:'不可入队'}）`);
  return [`${channel}提醒：候选 ${preview.candidates} 人次，${readyLabel} ${preview.ready} 人次。`,
    ...rows,'按渠道配置和去重规则入队。实际送达请查看发送记录。'].join('\n');
}
$('hrSmsScan').onclick=async()=>{
  const button=$('hrSmsScan');button.disabled=true;
  try{
    const p=(await api('POST','/api/v1/hr/contracts/sms/preview',{})).body;
    if(!p.enabled){ok('短信提醒未开启或手机网关未配置');return;}
    const epoch=state.epoch,token=state.token;
    if(!await askConfirmation(reminderReview(p,'短信','可入队'),{title:'确认短信提醒范围',confirmText:'确认入队'}))return;
    if(epoch!==state.epoch||token!==state.token)return;
    const r=(await api('POST','/api/v1/hr/contracts/sms/scan',{confirmationId:p.confirmationId})).body;
    ok('已入队 '+r.queued+' 条短信；实际送达请查看发送记录');await loadHrSms();
  }
  catch(error){fail(error);}finally{button.disabled=false;}
};
async function loadHrNotifications() {
  try {
    const result=(await api('GET','/api/v1/hr/contracts/expiry?days=30')).body;
    const items=result.items||[];
    $('hrNotificationRows').innerHTML=items.length?items.map(c=>`<tr>
      <td>${esc(c.displayName)}</td><td>${c.expiryStatus==='expired'?'合同已到期':'合同即将到期'}：${esc(c.contractCode)}</td>
      <td>${esc(c.endDate)}</td><td><button class="ghost" data-hr-alert="${esc(c.employeeId)}">查看档案</button></td></tr>`).join('')
      :'<tr><td colspan="4">当前没有合同预警。</td></tr>';
    document.querySelectorAll('[data-hr-alert]').forEach(button=>button.onclick=()=>openHrEmployee(button.dataset.hrAlert));
  }catch(error){fail(error);}
}
function hrGranted(employeeId) {
  const grants=(state.hrAccess&&state.hrAccess.items)||[];
  return grants.some(g=>g.employeeId===employeeId&&g.active);
}
async function loadHrAccess() {
  try {
    state.hrAccess=(await api('GET','/api/v1/admin/hr-access')).body;
    renderHrFilters();await renderHrAccess();
  } catch(error){fail(error);}
}
let hrAccessSequence=0;
async function renderHrAccess() {
    const sequence=++hrAccessSequence;
    const body={};const q=$('hrAccessQuery').value.trim();if(q)body.q=q;
    for(const [id,key] of [['hrAccessDepartment','departmentId'],['hrAccessTeam','teamId'],['hrAccessPlacement','placementType'],['hrAccessActive','active'],['hrAccessPosition','positionId']])
      if($(id).value)body[key]=$(id).value;
    let matched;
    try {matched=(await api('POST','/api/v1/admin/employees/search',body)).body.items||[];}
    catch(error){fail(error);return;}
    if(sequence!==hrAccessSequence)return;
    const ids=new Set(matched.map(e=>e.id));
    const employees=(state.hrAccess?.employees||[]).filter(e=>ids.has(e.id));
    $('hrAccessRows').innerHTML=employees.map(e=>`<tr>
      <td>${esc(e.displayName)}</td><td>${esc([e.departmentName,e.teamName].filter(Boolean).join(' / ')||'未设置')}</td>
      <td>${e.active?(hrGranted(e.id)?'已授权人事':'未授权'):'已离职'}</td>
      <td>${e.active?`<button class="${hrGranted(e.id)?'ghost':'primary'}" data-hr-access="${esc(e.id)}" data-hr-granted="${hrGranted(e.id)?'true':'false'}">${hrGranted(e.id)?'撤销人事访问':'授予人事访问'}</button>`:''}</td></tr>`).join('');
    document.querySelectorAll('[data-hr-access]').forEach(button=>button.onclick=()=>toggleHrAccess(button.dataset.hrAccess,button.dataset.hrGranted==='true'));
}
async function toggleHrAccess(employeeId,current) {
  if(current){
    if(!await askConfirmation('撤销该员工的人事访问？旧人事会话将无法继续读取档案或合同。',{title:'撤销人事访问',confirmText:'撤销'}))return;
  }
  try {
    if(current)await api('DELETE','/api/v1/admin/hr-access/'+employeeId,undefined,{key:newKey()});
    else await api('PUT','/api/v1/admin/hr-access/'+employeeId,{}, {key:newKey()});
    ok(current?'已撤销人事访问':'已授予人事访问');
    await loadHrAccess();
  } catch(error){fail(error);}
}

$('hrRefresh').onclick=loadHrEmployees;
$('hrNew').onclick=openOnboarding;
$('hrNotificationRefresh').onclick=loadHrNotifications;
$('hrQuery').addEventListener('keydown',event=>{if(event.key==='Enter'){invalidateHrSearch();loadHrEmployees();}});
$('hrQuery').oninput=scheduleHrLoad;
for(const id of ['hrDepartment','hrTeam','hrPlacement','hrActive','hrPosition'])
  $(id).onchange=()=>{invalidateHrSearch();if(id==='hrDepartment')renderHrFilters();loadHrEmployees();};
$('hrClear').onclick=()=>{invalidateHrSearch();for(const id of ['hrQuery','hrDepartment','hrTeam','hrPlacement','hrActive','hrPosition'])$(id).value='';renderHrFilters();loadHrEmployees();};
for(const id of ['hrAccessQuery','hrAccessDepartment','hrAccessTeam','hrAccessPlacement','hrAccessActive','hrAccessPosition'])
  $(id).oninput=()=>{if(id==='hrAccessDepartment')renderHrFilters();renderHrAccess();};
$('hrAccessClear').onclick=()=>{for(const id of ['hrAccessQuery','hrAccessDepartment','hrAccessTeam','hrAccessPlacement','hrAccessActive','hrAccessPosition'])$(id).value='';renderHrFilters();renderHrAccess();};
$('hrBack').onclick=()=>selectTab('hr-employees',document.querySelector('[data-tab="hr-employees"]'));
$('hrDutiesSave').onclick=saveHrDuties;
$('hrContractCreate').onclick=createHrContract;
$('hrContractTemplate').onclick=downloadTemplate;
$('hrContractPreview').onclick=previewHrContract;
$('hrContractFile').onchange=()=>{
  if(contractDraft)contractDraft.ticket=null;
  $('hrContractSigned').checked=false;
  const hadPreview=!!state.hrContractPreview;
  if(hadPreview){clearRecognitionValues(state.hrContractPreview);state.hrContractPreview=null;$('hrContractSigned').checked=false;}
  $('hrContractStatus').textContent=hadPreview?'已更换合同文件，旧识别结果已清除，请重新识别并核对。':'已选择文件，请识别并核对合同字段。';
};
$('contractCorrectionSave').onclick=saveContractCorrection;
$('contractCorrectionCancel').onclick=()=>$('contractCorrectionDialog').close();
$('contractMaterialSave').onclick=saveContractMaterial;
$('contractMaterialCancel').onclick=()=>$('contractMaterialDialog').close();
$('hrExpiryRefresh').onclick=()=>loadHrExpiry(true);
$('hrPasswordSave').onclick=async()=>{
  $('hrAccountError').textContent='';
  try{
    await api('POST','/api/v1/auth/password',{currentPassword:$('hrCurrentPassword').value,newPassword:$('hrNewPassword').value},{key:newKey()});
    logout();$('loginError').textContent='密码已更新，请重新登录';
  }catch(error){$('hrAccountError').textContent=safeAdminMessage(error);}
};
