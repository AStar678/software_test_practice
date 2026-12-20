## Why

当前劳动合同 PDF 填写不便，识别主要服务建号，员工档案缺乏实际薪资和劳动条款。管理端代码集中在较大的 HTML 文件中，合同、组织和导入流程需要清晰的代码维护边界。

## What Changes

- 将默认可填写合同模板及自动识别改为 DOCX，增加工作内容、试用期、劳动报酬、工时、休假和社保福利等实际条款。
- 入职对话框顶部提供下载模板、上传及识别，回填员工与合同资料，人工核对后选择组织位置并提交。
- 在获授权人事的员工详情展示合同补充信息，关联具体合同和续签历史，仅供档案查阅。
- 归档支持 DOCX，历史 PDF 仍可按既有权限下载，保留签署扫描 PDF 的手填办理方式。
- 按业务职责拆分管理端 CSS 和 JavaScript，并确保现有入口和资源打包可用。
- 交付可填写的 DOCX 模板和已填写合成员工信息的 DOCX 识别示例。

## Capabilities

### New Capabilities

### Modified Capabilities

- `hr-workspace`：DOCX 模板、识别、合同条款档案及签署件归档与演示。
- `pandora-requirements-aligned-prototype`：独立入职支持新的合同格式和前置识别流程。

## Impact

- `admin.html`、业务 JS/CSS、商城导入脚本及后端静态资源打包。本 change 在 `simplify-store-crm` 完成后实施。
- 后端 HR 合同解析、模板下载、入职、续签、附件、字段持久化、授权投影、演示及测试。复用已有 Apache POI，保留已有 PDF 读取兼容能力。
