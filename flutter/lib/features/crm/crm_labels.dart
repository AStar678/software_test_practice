const crmProfileFieldLabels = <String, String>{
  'kind': '客户类型',
  'name': '客户名称',
  'phone': '联系电话',
  'email': '邮箱',
  'profileSource': '档案来源',
  'remarks': '备注',
  'serviceNeed': '服务需求',
};

const crmContactFieldLabels = <String, String>{
  'name': '姓名',
  'title': '职务',
  'phone': '电话',
  'email': '邮箱',
};

const crmKindLabels = <String, String>{
  'personal': '个人客户',
  'company': '企业客户',
};

const crmTaskStateLabels = <String, String>{
  'done': '已完成',
  'doing': '进行中',
  'todo': '未开始',
  'pending': '待审核',
  'open': '未完成',
  'overdue': '已逾期',
  'all': '全部',
  'urgent': '紧急',
  'high': '高',
  'medium': '中',
  'low': '低',
};

const crmGrantCategoryLabels = <String, String>{
  'profile': '基础资料',
  'contact': '联系人',
  'source': '信息来源',
  'customer_task': '客户任务',
  'follow_up': '跟进日志',
  'task_link': '任务关联',
  'report': '客户报表',
};

const crmGrantActionLabels = <String, String>{
  'read': '查看',
  'create': '新增',
  'update': '修改',
  'delete': '删除',
};

const crmSourceFieldLabels = <String, String>{
  'member_expiry': '会员到期日',
  'order_no': '订单编号',
  'goods_info': '商品信息',
  'order_status': '订单状态',
  'pay_status': '支付状态',
  'paid_amount': '实付金额',
  'ordered_at': '下单时间',
  'address': '收货地址',
  'activity_no': '活动编号',
  'activity_name': '活动名称',
  'activity_date': '活动日期',
  'remark': '备注',
};

String crmLabel(Object? value) {
  final text = value?.toString() ?? '';
  return crmProfileFieldLabels[text] ??
      crmContactFieldLabels[text] ??
      crmKindLabels[text] ??
      crmTaskStateLabels[text] ??
      crmGrantCategoryLabels[text] ??
      crmGrantActionLabels[text] ??
      crmSourceFieldLabels[text] ??
      text;
}

String crmKindLabel(String value) => crmKindLabels[value] ?? value;
String crmTaskStateLabel(String value) => crmTaskStateLabels[value] ?? value;
