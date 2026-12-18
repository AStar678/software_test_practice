#!/usr/bin/env python3
"""Compare two completed runs of the unchanged Android performance protocol."""
import argparse
import csv
from html import escape
import json
from pathlib import Path
import subprocess
import sys

from reportlab.lib import colors
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.units import mm
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.cidfonts import UnicodeCIDFont
from reportlab.platypus import SimpleDocTemplate, Paragraph, Table, TableStyle, Spacer


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('before', type=Path)
    parser.add_argument('after', type=Path)
    parser.add_argument('--output', required=True, type=Path)
    args = parser.parse_args()
    reports = []
    for run in [args.before, args.after]:
        subprocess.run([sys.executable, str(Path(__file__).with_name('report_android_performance.py')), str(run)], check=True, stdout=subprocess.DEVNULL)
        reports.append(json.loads((run.parent / 'analysis.json').read_text()))
    before, after = reports
    assert before['device']['device_id_sha256'] == after['device']['device_id_sha256']
    for key in ['ro.product.model', 'ro.build.version.release', 'ro.build.version.sdk']:
        assert before['device'][key] == after['device'][key]
    for key in ['physical_width', 'physical_height', 'device_pixel_ratio', 'business_date', 'profile_mode']:
        assert before['display'][key] == after['display'][key]
    fixture = json.loads((args.before / 'fixture.json').read_text())
    assert fixture == json.loads((args.after / 'fixture.json').read_text())
    refresh = [r['display']['display_refresh_rate_hz'] for r in reports]
    same_refresh = abs(refresh[0] - refresh[1]) < .1
    rows = []
    def add(scene, metric, a, b, unit):
        rows.append(dict(scenario=scene, metric=metric, before=a, after=b, unit=unit,
                         reduction_percent=round((a-b)/a*100, 2) if a else None))
    names = {'daily_list_scroll_500': '事项列表滚动', 'home_navigation_30_rounds': '页面切换', 'company_calendar_scroll': '公司日历滚动'}
    for a, b in zip(before['frames'], after['frames']):
        assert a['scenario'] == b['scenario']
        for key in ['build_p95_ms', 'raster_p95_ms', 'build_max_ms', 'over_16_67ms_percent']:
            add(a['scenario'], key, a[key], b[key], '%' if key.endswith('percent') else 'ms')
    ba = {v['action']: v for v in before['actions']}
    aa = {v['action']: v for v in after['actions']}
    for action in ['open_daily_list', 'return_home']:
        assert ba[action]['samples'] == aa[action]['samples'] == 30
        add(action, 'action_p95_ms', ba[action]['p95_ms'], aa[action]['p95_ms'], 'ms')
    add('process', 'pss_boundary_max_mb', before['pss_boundary_max_mb'], after['pss_boundary_max_mb'], 'MB')
    out = args.output
    out.mkdir(parents=True, exist_ok=True)
    (out / 'comparison.json').write_text(json.dumps(dict(before=before, after=after, comparison=rows, fixture=fixture, same_reported_refresh=same_refresh), ensure_ascii=False, indent=2)+'\n')
    with (out / '优化前后对比.csv').open('w') as handle:
        writer = csv.DictWriter(handle, rows[0].keys())
        writer.writeheader(); writer.writerows(rows)
    nav = next(r for r in rows if r['scenario'] == 'home_navigation_30_rounds' and r['metric'] == 'build_p95_ms')
    lead = f'Flutter 首页/当日事项列表切换 30 轮：Build P95 从 {nav["before"]:.3f} ms 降到 {nav["after"]:.3f} ms，下降 {nav["reduction_percent"]:.2f}%。这是同一台 HONOR MGI-AN00、Android 15、profile 模式、相同夹具与原测试脚本的前后两轮正式结果。'
    changes = [
        '首页日历由整窗 Column 改为按可见月份和周行构建的 ListView.builder；使用已知月份及周行高度保留精确滚动范围、日期命中和锚点。跨月拖动期间保留手势所属月份，结束后释放。',
        '月布局先筛出相交事项、一次排序，复用每周日期边界，减少重复扫描、排序与日期对象分配；无拖动时不再计算空的预览布局。',
        '控制器增加最多 12 个月的布局 LRU 缓存；数据修订、刷新、删除、账号切换均失效。缓存不以可变 Map 的对象身份判断数据是否变化。',
        '生产代码仅修改 Flutter 的 month_layout.dart、daily_items_providers.dart、daily_items_calendar.dart。完整 Flutter 回归 378 项通过；随机差分测试覆盖跨月跨年、闰年、无效逆序日期、命中顺序、状态、溢出和车道，另验证缓存失效与淘汰。',
    ]
    nav_before = next(r for r in before['frames'] if r['scenario'] == 'home_navigation_30_rounds')
    nav_after = next(r for r in after['frames'] if r['scenario'] == 'home_navigation_30_rounds')
    remaining = [
        f'切换 Build P95 仍高于 16.67 ms，超预算帧占比从 {nav_before["over_16_67ms_percent"]:.3f}% 降到 {nav_after["over_16_67ms_percent"]:.3f}%；卡顿尚未完全消除。',
        f'返回首页就绪 P95 从 {ba["return_home"]["p95_ms"]:.2f} ms 降到 {aa["return_home"]["p95_ms"]:.2f} ms；打开当日清单从 {ba["open_daily_list"]["p95_ms"]:.2f} ms 变为 {aa["open_daily_list"]["p95_ms"]:.2f} ms，基本不变。下一步应单独分析列表进入时的构建与文本布局开销。',
        f'切换 Raster P95 从 {nav_before["raster_p95_ms"]:.3f} ms 增至 {nav_after["raster_p95_ms"]:.3f} ms，仍低于统一参考预算。滚动场景各指标有升有降，不能宣称全部指标都改善。',
        '诊断试运行中，仅计算与缓存优化的切换 Build P95 为 51.395 ms；加入月份按需构建为 31.853 ms；最终月份与周行按需构建为 31.847 ms。周行裁剪未在整体 P95 中展现独立增益；这些单轮顺序试验不是严格消融。',
    ]
    limits = [
        f'两轮设备报告刷新率：{refresh[0]:.2f} / {refresh[1]:.2f} Hz。'+('读数一致。' if same_refresh else '读数不同，受自适应刷新影响；仅比较统一 16.67 ms 阈值，不混用各自刷新率超预算比例。'),
        'Build 包括框架构建、布局与绘制，Raster 为另一流水线阶段；二者不相加。超预算帧比例不是系统实测掉帧率。',
        '切换耗时包含测试 pump、路由与数据就绪，不是人工触摸延迟；列表滚动含 450 ms 稳定期，公司日历进入含 3 秒等待，这两项不作为页面响应改善结论。',
        'PSS 只在场景边界采样，最大边界观测值不是运行峰值；profile 与集成测试框架有额外开销，短测不能判断泄漏或代表 release 内存。',
        '每轮列表 30 次 fling、页面切换 30 轮、公司日历 20 次 fling；500 条当日事项。没有宿主机并发压测或构建任务叠加。',
        '为避免先前 90 Hz 与试运行 60 Hz 混用，本报告使用重新运行的原始 APK 和最终 APK 前后对照；首次基线与中间试运行保留在本机，不作为主表数据。',
        '单台手机、各一轮，未做多轮随机交错实验或逐项消融。电量、温度、动态刷新和系统负载仍可能影响结果，不能把全部差异归因于某一条代码。',
        '两轮均通过并清理独立测试包、反向端口映射和临时数据库；原手机应用和普通服务保留。未发布或替换用户日常使用的应用。',
    ]
    values = [['场景 / 指标', '优化前', '优化后', '下降']]
    for r in rows:
        label = names.get(r['scenario'], {'open_daily_list':'打开当日列表','return_home':'返回首页','process':'进程'}.get(r['scenario'],r['scenario']))
        metric = {'build_p95_ms':'Build P95', 'raster_p95_ms':'Raster P95','build_max_ms':'Build 最大值','over_16_67ms_percent':'超 16.67ms 帧占比','action_p95_ms':'就绪 P95','pss_boundary_max_mb':'边界 PSS 最大值'}[r['metric']]
        values.append([label+' / '+metric, f'{r["before"]:.3f} {r["unit"]}', f'{r["after"]:.3f} {r["unit"]}', f'{r["reduction_percent"]:.2f}%'])
    table = '| '+' | '.join(values[0])+' |\n|---|---:|---:|---:|\n'+'\n'.join('| '+' | '.join(v)+' |' for v in values[1:])
    sections = [('改动与验证', changes), ('剩余瓶颈', remaining), ('测量范围与限制', limits)]
    markdown = '# Flutter 页面切换优化对比\n\n'+lead+'\n\n'+table+'\n\n'
    for title, paragraphs in sections:
        markdown += '## '+title+'\n\n'+'\n\n'.join(paragraphs)+'\n\n'
    markdown += '## APK 身份\n\n优化前 SHA-256：`'+before['device']['apk_sha256']+'`\n\n优化后 SHA-256：`'+after['device']['apk_sha256']+'`\n'
    (out / 'Flutter页面切换优化对比.md').write_text(markdown)
    pdfmetrics.registerFont(UnicodeCIDFont('STSong-Light'))
    body = ParagraphStyle('body', fontName='STSong-Light', fontSize=10, leading=16, spaceAfter=8, wordWrap='CJK')
    title = ParagraphStyle('heading', parent=body, fontSize=18, leading=24, spaceAfter=12, textColor=colors.HexColor('#146C80'))
    cell = ParagraphStyle('cell', parent=body, fontSize=9, leading=13, spaceAfter=0)
    story = [Paragraph('Flutter 页面切换优化对比', title), Paragraph(escape(lead), body)]
    table_pdf = Table([[Paragraph(escape(v), cell) for v in row] for row in values], colWidths=[210,95,95,80], repeatRows=1)
    table_pdf.setStyle(TableStyle([('BACKGROUND',(0,0),(-1,0),colors.HexColor('#E6F0F2')),('VALIGN',(0,0),(-1,-1),'TOP'),('LINEBELOW',(0,0),(-1,-1),.3,colors.HexColor('#D6E1E5')),('TOPPADDING',(0,0),(-1,-1),5),('BOTTOMPADDING',(0,0),(-1,-1),5)]))
    story.extend([table_pdf, Spacer(1,12)])
    for heading, paragraphs in sections:
        story.append(Paragraph(heading,title))
        story.extend(Paragraph(escape(p),body) for p in paragraphs)
    def footer(canvas, doc):
        canvas.setFont('STSong-Light',8); canvas.drawString(16*mm,12*mm,'Pandora / Flutter profile / '+after['display']['business_date']); canvas.drawRightString(194*mm,12*mm,str(doc.page))
    SimpleDocTemplate(str(out/'Flutter页面切换优化对比.pdf'), pagesize=(210*mm,297*mm), leftMargin=16*mm,rightMargin=16*mm,topMargin=16*mm,bottomMargin=20*mm).build(story,onFirstPage=footer,onLaterPages=footer)
    print(json.dumps(rows,ensure_ascii=False,indent=2))


if __name__ == '__main__':
    main()
