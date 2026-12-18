#!/usr/bin/env python3
"""Compare two complete, parameter-matched Week13 JMeter runs without editing raw data."""
import argparse
import csv
import hashlib
from html import escape
import json
import os
from pathlib import Path
import statistics

os.environ.setdefault('MPLCONFIGDIR','/private/tmp/week13-mpl')
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from reportlab.lib import colors
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.units import mm
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.cidfonts import UnicodeCIDFont
from reportlab.platypus import SimpleDocTemplate, Paragraph, Table, TableStyle, Spacer, Image, PageBreak


def waiting(root, name):
    with (root/name/'results.jtl').open() as h:samples=list(csv.DictReader(h))
    first=min(int(r['timeStamp']) for r in samples);last=max(int(r['timeStamp'])+int(r['elapsed']) for r in samples)
    with (root/name/'jmx.csv').open() as h:rows=[r for r in csv.DictReader(h) if first<=int(r['timestamp'])<=last]
    return round(statistics.mean(int(r['db_pending']) for r in rows),2)


def backlog_windows(root, names):
    with (root/'event-backlog.csv').open() as h: observations=list(csv.DictReader(h))
    result={}
    for name in names:
        with (root/name/'results.jtl').open() as h: samples=list(csv.DictReader(h))
        first=min(int(r['timeStamp']) for r in samples)
        last=max(int(r['timeStamp'])+int(r['elapsed']) for r in samples)
        rows=[r for r in observations if first<=int(r['timestamp'])<=last]
        if rows:
            result[name]={'samples':len(rows),'pending_max':max(int(r['pending_events']) for r in rows),
                'recipientless_pending_max':max(int(r['recipientless_pending']) for r in rows),
                'pending_last':int(rows[-1]['pending_events'])}
    return result


def main():
    parser=argparse.ArgumentParser();parser.add_argument('before',type=Path);parser.add_argument('after',type=Path)
    parser.add_argument('--output',type=Path,required=True);args=parser.parse_args()
    before=json.loads((args.before/'summary.json').read_text());after=json.loads((args.after/'summary.json').read_text())
    assert before.get('fixture_cleaned') and after.get('fixture_cleaned')
    assert len(before['stages'])==len(after['stages'])==12
    for key in ['users','baseline_tasks','configuration','working_criterion']:
        assert before[key]==after[key],('Incomparable setting',key)
    b={s['name']:s for s in before['stages']};a={s['name']:s for s in after['stages']}
    for name in b:
        for key in ['mode','users','duration','think_ms']:assert b[name][key]==a[name][key],(name,key)
    out=args.output;out.mkdir(parents=True,exist_ok=True);fig=out/'comparison-figures';fig.mkdir(exist_ok=True)
    rows=[]
    for name in b:
        if name=='pilot':continue
        old,new=b[name],a[name]
        rows.append({'stage':name,'users':old['users'],'before_rps':old['successful_rps'],'after_rps':new['successful_rps'],
            'rps_change_percent':round((new['successful_rps']/old['successful_rps']-1)*100,2),
            'before_p95_ms':old['p95_ms'],'after_p95_ms':new['p95_ms'],
            'p95_reduction_percent':round((1-new['p95_ms']/old['p95_ms'])*100,2),
            'before_error_percent':old['error_percent'],'after_error_percent':new['error_percent'],
            'before_pending_mean':waiting(args.before,name),'after_pending_mean':waiting(args.after,name),
            'before_pending_max':old['db_pending_max'],'after_pending_max':new['db_pending_max'],
            'before_tasks_after':old['task_count_after'],'after_tasks_after':new['task_count_after']})
    with (out/'优化前后对比.csv').open('w') as h:
        w=csv.DictWriter(h,rows[0].keys());w.writeheader();w.writerows(rows)
    load=[r for r in rows if r['stage'].startswith(('idle','load','stress'))]
    plt.rcParams.update({'font.family':'DejaVu Sans','font.size':10,'axes.spines.top':False,'axes.spines.right':False})
    figure,axes=plt.subplots(2,2,figsize=(9,6),layout='constrained');x=[r['users'] for r in load]
    daily_before=[b[r['stage']]['endpoints']['POST daily item']['p95_ms'] for r in load]
    daily_after=[a[r['stage']]['endpoints']['POST daily item']['p95_ms'] for r in load]
    metrics=[(axes[0,0],daily_before,daily_after,'Create daily item P95','Milliseconds'),
        (axes[0,1],[r['before_p95_ms'] for r in load],[r['after_p95_ms'] for r in load],'Mixed workload P95','Milliseconds'),
        (axes[1,0],[r['before_rps'] for r in load],[r['after_rps'] for r in load],'Successful throughput','Requests / second'),
        (axes[1,1],[r['before_pending_mean'] for r in load],[r['after_pending_mean'] for r in load],'DB connection waiters','Mean sampled waiters')]
    for ax,old,new,title,ylabel in metrics:
        ax.plot(x,old,'--o',color='#B76740',label='Before');ax.plot(x,new,'-o',color='#146C80',label='After')
        ax.set_xscale('log',base=2);ax.set_xticks(x,[str(v) for v in x]);ax.set_title(title,loc='left',fontweight='bold')
        ax.set_ylabel(ylabel);ax.set_xlabel('Concurrent virtual users');ax.grid(alpha=.2);ax.legend(fontsize=8)
    figure.savefig(fig/'before-after.png',dpi=200);figure.savefig(fig/'before-after.svg');plt.close(figure)
    daily_old=b['load_8']['endpoints']['POST daily item'];daily_new=a['load_8']['endpoints']['POST daily item']
    peak=next(r for r in rows if r['stage']=='stress_256')
    overall_errors_old=sum(s['errors'] for n,s in b.items() if n!='pilot')
    overall_errors_new=sum(s['errors'] for n,s in a.items() if n!='pilot')
    conclusions=[
        f'8 并发创建每日事项 P95：{daily_old["p95_ms"]:.0f} → {daily_new["p95_ms"]:.0f} 毫秒，下降 {(1-daily_new["p95_ms"]/daily_old["p95_ms"])*100:.1f}%；P99：{daily_old["p99_ms"]:.0f} → {daily_new["p99_ms"]:.0f} 毫秒。',
        f'256 并发混合负载 P95：{peak["before_p95_ms"]:.0f} → {peak["after_p95_ms"]:.0f} 毫秒；成功吞吐：{peak["before_rps"]:.2f} → {peak["after_rps"]:.2f} 请求/秒。',
        f'正式请求失败数：优化前 {overall_errors_old}，优化后 {overall_errors_new}；256 并发错误率 {peak["before_error_percent"]:.3f}% → {peak["after_error_percent"]:.3f}%。',
        f'256 并发连接等待人数均值：{peak["before_pending_mean"]:.2f} → {peak["after_pending_mean"]:.2f}；采样峰值：{peak["before_pending_max"]} → {peak["after_pending_max"]}。队列长度与等待耗时是不同指标。']
    overall_pass=max((s['users'] for s in a.values() if s['name'].startswith(('idle','load','stress'))
                      and s['working_criterion_pass']),default=0)
    endpoints_pass=max((s['users'] for s in a.values() if s['name'].startswith(('idle','load','stress'))
                        and all(v['p95_ms']<=1000 and v['error_percent']<=1 for v in s['endpoints'].values())),default=0)
    conclusions.append(f'优化后混合负载整体满足工作判据的最大已测档位为 {overall_pass} 并发；每个核心接口分别满足判据的最大已测档位为 {endpoints_pass} 并发。这两个数字不是生产用户容量。')
    backlog=backlog_windows(args.after,a)
    backlog_text='事件积压只统计每档实际 HTTP 测量窗口内的 10 秒样本；没有优化前同口径数据，不能据此量化前后提升。'
    backlog_text+='；'.join(f'{name} 待投递峰值 {backlog[name]["pending_max"]}、末次 {backlog[name]["pending_last"]}'
                            for name in ['stress_256','soak_8'] if name in backlog)+'。'
    backlog_text+=f'测量窗口内无接收人的待投递事件峰值为 {max(r["recipientless_pending_max"] for r in backlog.values())}。采样峰值不是精确峰值，事件年龄也不能等同投递耗时。'
    changes=[
        '提醒扫描先计算是否达到提醒节点，再查询接收人；1,200 条未来任务的单元回归只执行一次列表查询，避免在公司锁内为每条未来任务执行额外 SQL。',
        '事件 worker 在一个投递事务内复用组织树和收件人权限，事务结束即丢弃；保留当前权限复核、撤回和去重规则。',
        '没有接收人的事件在原业务事务内标记完成，仍保留审计与事件历史；有接收人的事件继续由 worker 复核权限后投递，避免私有事项占用通知批次。',
        '每日事项与新建任务采用公司共享锁作为权限屏障，并由 V54 独立的 actor_write_guards 行锁串行化同一员工的命令。组织变更和现有任务修改保留公司独占锁。',
        '员工互斥行与用户表分离，避免任务互相分配时与用户外键锁交叉；互斥行使用原子 upsert 直接获得独占锁，避免共享锁升级竞争。',
        '管理层任务可见性子查询固定从当前任务版本的负责人索引开始连接，避免统计信息改变时为每条任务扫描整个部门；租户、在职状态和人员类型条件全部保留。']
    settings='JMeter 5.6.3；256 个账号、1,200 条起始任务；相同 80% 读/20% 写比例；相同并发档位、时长、爬升、超时和断言；Hikari 8；应用/JMeter 最大堆各 768 MB。每档均恢复基线并重启、预热。'
    limits=[
        '这是同一开发机先后运行的单轮比较；负载发生器、应用、共享 MySQL 及其他本机活动会争用资源，不提供统计置信区间或生产容量承诺。',
        '本轮额外每 10 秒只读采样当前临时库的事件积压，用于检查后台压力；有少量采样开销，未修正或筛除原始响应样本。',
        '两次基线的业务规模、内容和权限分布相同，随机 ID 与创建时刻重新生成；V54 增加员工互斥表。优化后吞吐增加时，本档创建的数据也更多。',
        '1 秒 P95、1% 错误率仍是原先注明的本轮工作判据，不是新设的产品 SLA。应分别检查核心接口，整体 P95 不能替代每接口判据。',
        '锁拆分只用于独立私有事项及服务器生成新 ID 的任务创建。审批、现有任务修改、父子关系调整和组织权限变更继续使用原有跨对象锁边界。',
        '当前执行计划优化面向本次每任务少量负责人的分布；大量负责人、很小管理范围等分布需另测。固定连接顺序的提示应随表结构与数据分布重新评估。',
        '本次比较评估整组优化，未做逐项消融；静态 EXPLAIN 核验中两种查询约 13 毫秒、可见任务集合相同，因此不能将整体收益单独归因于查询提示。',
        '未修改当前 8080 服务或普通业务库；上线新版时需通过现有 Flyway 流程执行 V54。暂未测多实例、大量 SSE、长时间耐久性和批量 PDF/Excel。']
    if not a['stress_256']['working_criterion_pass']:
        limits.insert(0,'优化后 256 并发仍未满足本轮整体工作判据，不能宣称该档位已经达标。')
    driver_manifest=json.loads((args.before.parent/'SHA256SUMS.json').read_text())
    drivers={}
    for name in ['run_week13.py','week13.jmx','Week13Monitor.java']:
        rel='backend/tests/performance/'+name;sha=hashlib.sha256((Path(__file__).parent/name).read_bytes()).hexdigest()
        drivers[name]={'sha256':sha,'same_as_before':sha==driver_manifest[rel]['sha256']};assert drivers[name]['same_as_before']
    data={'before_sha256':before['jar_sha256'],'after_sha256':after['jar_sha256'],'matched_drivers':drivers,
          'rows':rows,'conclusions':conclusions,'changes':changes,'limits':limits,'event_backlog_after':backlog}
    (out/'comparison.json').write_text(json.dumps(data,ensure_ascii=False,indent=2)+'\n')
    table='| 场景 | 并发 | 成功吞吐 前→后 | P95 ms 前→后 | 错误率 前→后 | 等待人数均值 前→后 |\n|---|---:|---:|---:|---:|---:|\n'
    table+='\n'.join(f'| {r["stage"]} | {r["users"]} | {r["before_rps"]:.2f} → {r["after_rps"]:.2f} | {r["before_p95_ms"]:.0f} → {r["after_p95_ms"]:.0f} | {r["before_error_percent"]:.3f}% → {r["after_error_percent"]:.3f}% | {r["before_pending_mean"]:.2f} → {r["after_pending_mean"]:.2f} |' for r in rows)
    endpoint_table='| 8 并发接口 | P95 ms 前→后 | P99 ms 前→后 |\n|---|---:|---:|\n'
    endpoint_table+='\n'.join(f'| {label} | {old["p95_ms"]:.0f} → {a["load_8"]["endpoints"][label]["p95_ms"]:.0f} | {old["p99_ms"]:.0f} → {a["load_8"]["endpoints"][label]["p99_ms"]:.0f} |' for label,old in b['load_8']['endpoints'].items())
    md='# 后端优化与同方案复测对比\n\n'+ '\n\n'.join(conclusions)+'\n\n## 修改与原因\n\n'+ '\n\n'.join(changes)
    md+='\n\n## 可比性\n\n'+settings+'测试驱动、JMX 与监控程序的 SHA-256 均与原结果包一致。\n\n'
    md+='优化前开始时间：'+before['started']+'；优化后开始时间：'+after['started']+'。\n\n'+table
    md+='\n\n![前后对比](comparison-figures/before-after.png)\n\n'+endpoint_table
    md+='\n\n## 后台事件积压\n\n'+backlog_text
    md+='\n\n## 正确性与升级\n\n302 项单元测试通过；每日事项 72 项 API 检查及通知浏览器回归通过。真实 MySQL 竞争检查覆盖不同员工独立提交、同键重试、版本竞争、等待时权限变化拒绝、员工互相分配任务，以及新建任务幂等。V53→V54 隔离升级已验证账号和组织位置记录保留，升级后可正常写入。\n\n'
    md+='独立锁与 FK 锁依据见 [MySQL InnoDB 锁说明](https://dev.mysql.com/doc/refman/8.0/en/innodb-locks-set.html)。管理层查询的前后可见任务 ID 集合相同，执行计划保留在 visibility-plan-comparison.json。\n\n## 适用范围\n\n'+'\n\n'.join(limits)
    md+=f'\n\n优化前 JAR SHA-256：`{before["jar_sha256"]}`\n\n优化后 JAR SHA-256：`{after["jar_sha256"]}`\n'
    (out/'后端优化前后对比.md').write_text(md)
    pdfmetrics.registerFont(UnicodeCIDFont('STSong-Light'))
    body=ParagraphStyle('body',fontName='STSong-Light',fontSize=10,leading=16,spaceAfter=8,wordWrap='CJK',textColor=colors.HexColor('#24333C'))
    title=ParagraphStyle('title',parent=body,fontSize=21,leading=29,spaceAfter=16,textColor=colors.HexColor('#146C80'))
    head=ParagraphStyle('head',parent=body,fontSize=14,leading=21,spaceBefore=7,spaceAfter=10,textColor=colors.HexColor('#146C80'))
    cell=ParagraphStyle('cell',parent=body,fontSize=8,leading=12,spaceAfter=0)
    story=[]
    def p(text,style=body):story.append(Paragraph(escape(str(text).replace('→',' -> ').replace('·','/')),style))
    def tab(values,widths):
        t=Table([[Paragraph(escape(str(v)),cell) for v in row] for row in values],colWidths=widths,repeatRows=1)
        t.setStyle(TableStyle([('BACKGROUND',(0,0),(-1,0),colors.HexColor('#E6F0F2')),('VALIGN',(0,0),(-1,-1),'TOP'),
            ('LINEBELOW',(0,0),(-1,0),.8,colors.HexColor('#146C80')),('LINEBELOW',(0,1),(-1,-1),.3,colors.HexColor('#D6E1E5')),
            ('TOPPADDING',(0,0),(-1,-1),6),('BOTTOMPADDING',(0,0),(-1,-1),6)]));story.append(t);story.append(Spacer(1,10))
    p('后端优化与性能复测对比',title)
    for text in conclusions:p(text)
    p('相同方案',head);p(settings);p('驱动、JMX 和监控程序逐字节校验一致；原始优化前数据保留，未用重采样替换。')
    p('开始时间：优化前 '+before['started']+'；优化后 '+after['started'])
    p('实现与正确性',head)
    for text in changes:p(text)
    story.append(PageBreak());p('阶梯负载前后比较',title)
    tab([['场景 / 并发','成功请求/秒 前/后','P95 ms 前/后','错误率 前/后'],*[[r['stage']+' / '+str(r['users']),f'{r["before_rps"]:.2f} / {r["after_rps"]:.2f}',f'{r["before_p95_ms"]:.0f} / {r["after_p95_ms"]:.0f}',f'{r["before_error_percent"]:.3f}% / {r["after_error_percent"]:.3f}%'] for r in rows]],[120,120,120,120])
    p('正值下降比例表示延迟改善，负值表示变慢；完整均值、P95、P99、错误码和资源数据见原始 JTL 及 CSV。登录链路未直接修改，其变化不单独归因于本次锁优化。')
    story.append(PageBreak());p('长尾、吞吐与数据库排队',title)
    story.append(Image(str(fig/'before-after.png'),width=480,height=320))
    p('8 并发核心接口',head)
    tab([['接口','P95 ms 前/后','P99 ms 前/后'],*[[label,f'{old["p95_ms"]:.0f} / {a["load_8"]["endpoints"][label]["p95_ms"]:.0f}',f'{old["p99_ms"]:.0f} / {a["load_8"]["endpoints"][label]["p99_ms"]:.0f}'] for label,old in b['load_8']['endpoints'].items()]],[200,140,140])
    story.append(PageBreak());p('验证、部署与适用范围',title)
    p('302 项单元测试、72 项每日事项 API 检查和通知浏览器回归通过。真实 MySQL 检查验证员工之间独立提交、同键与版本竞争、权限变更屏障、互相分配任务，以及新任务幂等。')
    p('V54 为增量建表迁移，不改写历史迁移、不删除现有业务记录；V53 升级后账号与位置记录保留，并验证新写入成功。')
    p('后台事件积压',head);p(backlog_text)
    for text in limits:p(text)
    p('复现与原始证据',head);p('按 backend/tests/performance/README.md 运行相同驱动，再用 compare_week13.py 比较两次完整输出。正式每档 JTL、JMeter HTML、CPU/内存/I/O 和 JMX 文件均保留；私有账号文件和数据库快照已清除。')
    p('JAR 校验',head);p('Before: '+before['jar_sha256']);p('After: '+after['jar_sha256'])
    def footer(c,doc):c.setFont('STSong-Light',8);c.drawString(16*mm,12*mm,'潘多拉 / 优化前后复测 / 2026-12-17');c.drawRightString(194*mm,12*mm,str(doc.page))
    SimpleDocTemplate(str(out/'后端优化前后对比.pdf'),pagesize=(210*mm,297*mm),leftMargin=16*mm,rightMargin=16*mm,topMargin=16*mm,bottomMargin=20*mm,title='后端优化前后性能对比').build(story,onFirstPage=footer,onLaterPages=footer)
    print(json.dumps({'conclusions':conclusions,'output':str(out)},ensure_ascii=False),flush=True)


if __name__=='__main__':main()
