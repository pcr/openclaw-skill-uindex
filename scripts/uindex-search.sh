#!/usr/bin/env python3
import sys
import urllib.parse
import re
import subprocess
import os
import webbrowser
from dataclasses import dataclass
from collections import OrderedDict

HTML_DIR = "/tmp/uindex-results"
os.makedirs(HTML_DIR, exist_ok=True)

@dataclass
class TorrentResult:
    title: str
    magnet: str
    size: str
    seeders: int
    leechers: int
    resolution: str = ""
    hdr: str = ""
    dv: str = ""
    source: str = ""
    has_chinese: bool = False
    publisher: str = ""
    features: list = None
    
    def __post_init__(self):
        if self.features is None:
            self.features = []

def parse_quality_info(title: str):
    info = {'resolution': '', 'hdr': '', 'dv': '', 'source': '', 'has_chinese': False, 'publisher': '', 'features': []}
    
    if '2160p' in title or '4K' in title.upper():
        info['resolution'] = '4k'
    elif '1080p' in title:
        info['resolution'] = '1080p'
    elif '720p' in title:
        info['resolution'] = '720p'
    elif '480p' in title:
        info['resolution'] = '480p'
    
    if 'HDR10' in title.upper():
        info['hdr'] = 'hdr10'
    elif 'HDR' in title.upper():
        info['hdr'] = 'hdr'
    
    if 'DV' in title.upper() or 'DOLBY VISION' in title.upper():
        info['dv'] = 'dv'
    
    for s in ['WEB-DL', 'WEBRip', 'Bluray', 'BluRay', 'REMUX', 'BRRip', 'BDRip']:
        if s.upper() in title.upper():
            info['source'] = s.lower().replace('-', '')
            break
    
    if any(x in title.upper() for x in ['CHINESE', 'CANTONESE', 'MANDARIN', '中文字幕', '字幕']):
        info['has_chinese'] = True
    
    # 解析发布者
    # 常见格式: "codec-PUBLISHER" 如 "h264-ETHEL", "x264-mSD", "x265-MeGusta"
    # 或 "[PUBLISHER]" 如 "[BTM]"
    publisher_patterns = [
        r'[-\s]([a-z0-9]+)-\[?UIndex\.org\]?$',  # 格式: "...-ETHEL" 或 "...-[UIndex.org]"
        r'\[([a-z0-9]+)\]\s*$',  # 格式: "[PUBLISHER]"
        r'-\.?([a-z0-9]+)$',  # 格式: "-PUBLISHER"
    ]
    
    publisher = ''
    for pattern in publisher_patterns:
        match = re.search(pattern, title, re.IGNORECASE)
        if match:
            publisher = match.group(1).lower()
            # 排除已知的编码特性
            encoding_exclude = ['x265', 'h265', 'x264', 'h264', 'xvid', 'av1', 'webdl', 'webrip', 
                              'ddp5', 'dd5', 'ddp51', 'dd51', 'atmos', 'aac', 'ac3', 'dts',
                              '10bit', '8bit', '1080p', '720p', '480p', '2160p', '4k', 'bluray']
            if publisher not in encoding_exclude and len(publisher) >= 3:
                break
            else:
                publisher = ''
    
    # 如果没找到，尝试从最后部分解析（格式: "codecPUBLISHER"）
    if not publisher:
        parts = title.split()
        if parts:
            last_part = parts[-1]
            # 尝试分离编码和发布者: "h264-ETHEL" -> "ETHEL"
            if '-' in last_part:
                parts2 = last_part.rsplit('-', 1)
                if len(parts2) == 2:
                    candidate = parts2[1].lower()
                    candidate = re.sub(r'[^a-z0-9]', '', candidate)
                    # 排除编码特性
                    if candidate not in ['x265', 'h265', 'x264', 'h264', 'xvid', 'av1', 'webdl', 'webrip'] and len(candidate) >= 3:
                        publisher = candidate
    
    info['publisher'] = publisher
    
    # 识别音视频编码特性并加入 features
    title_upper = title.upper()
    
    # 视频编码
    if 'H265' in title_upper or 'HEVC' in title_upper:
        info['features'].append('h.265')
    elif 'X265' in title_upper:
        info['features'].append('x265')
    elif 'H264' in title_upper or 'AVC' in title_upper:
        info['features'].append('h.264')
    elif 'X264' in title_upper:
        info['features'].append('x264')
    elif 'XVID' in title_upper:
        info['features'].append('xvid')
    elif 'AV1' in title_upper:
        info['features'].append('av1')
    
    # 音频编码
    if 'ATMOS' in title_upper:
        info['features'].append('atmos')
    elif 'DDP5' in title_upper or 'DD5' in title_upper or 'DDP51' in title_upper or 'DD51' in title_upper:
        info['features'].append('ddp5.1')
    elif 'DTS' in title_upper:
        info['features'].append('dts')
    elif 'AAC' in title_upper:
        info['features'].append('aac')
    elif 'AC3' in title_upper:
        info['features'].append('ac3')
    
    # 位深
    if '10BIT' in title_upper or '10BIT' in title:
        info['features'].append('10bit')
    elif '8BIT' in title_upper:
        info['features'].append('8bit')
    
    return info

def escape_html(text):
    return text.replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;').replace('"', '&quot;')

def search_uindex(keyword, category='0'):
    keyword_with_plus = keyword.replace(' ', '+')
    encoded_keyword = urllib.parse.quote(keyword_with_plus, safe='+')
    url = "https://uindex.org/search.php?search=%s&c=%s" % (encoded_keyword, category)
    
    print("搜索: %s (分类: %s)" % (keyword, category))
    print(url)
    print("=" * 50)
    
    try:
        result = subprocess.run(['curl', '-s', '-L', '-A', 'Mozilla/5.0', url], capture_output=True, text=True, timeout=30)
        html = result.stdout
    except Exception as e:
        print("获取失败: %s" % e)
        return
    
    if not html:
        print("无法获取结果")
        return
    
    records = html.split('</tr>')
    results = []
    
    for record in records:
        if 'magnet:?xt=urn:btih:' not in record:
            continue
        
        magnet_match = re.search(r"href='(magnet:[^']+)'", record)
        if not magnet_match:
            continue
        magnet = urllib.parse.unquote(magnet_match.group(1))
        
        title_matches = re.findall(r'>([^<]+)</a>', record)
        if len(title_matches) < 2:
            continue
        title = urllib.parse.unquote_plus(title_matches[1])
        
        size_match = re.search(r'>([\d.]+ (?:GB|MB|KB|B))</', record)
        size = size_match.group(1) if size_match else "未知"
        
        seeders_match = re.search(r"class='g'>([0-9,]+)<", record)
        seeders = int(seeders_match.group(1).replace(',', '')) if seeders_match else 0
        
        leechers_match = re.search(r"class='b'>([0-9,]+)<", record)
        leechers = int(leechers_match.group(1).replace(',', '')) if leechers_match else 0
        
        info = parse_quality_info(title)
        
        result = TorrentResult(
            title=title, magnet=magnet, size=size,
            seeders=seeders, leechers=leechers,
            resolution=info['resolution'], hdr=info['hdr'], dv=info['dv'],
            source=info['source'], has_chinese=info['has_chinese'],
            publisher=info['publisher'], features=info['features']
        )
        results.append(result)
    
    if not results:
        print("未找到结果")
        return
    
    results.sort(key=lambda x: -x.seeders)
    
    publishers = OrderedDict()
    for r in results:
        if r.publisher:
            publishers[r.publisher] = publishers.get(r.publisher, 0) + 1
    
    print("发布者统计: %s" % ', '.join(['%s(%d)' % (k, v) for k, v in list(publishers.items())[:10]]))
    
    for i, r in enumerate(results[:30], 1):
        tags = []
        if r.resolution:
            tags.append(r.resolution)
        if r.dv:
            tags.append(r.dv)
        elif r.hdr:
            tags.append(r.hdr)
        if r.source:
            tags.append(r.source)
        # 添加编码特性
        if r.features:
            tags.extend(r.features)
        if r.has_chinese:
            tags.append("中字")
        if r.publisher:
            tags.append(r.publisher)
        
        print("%d. %s..." % (i, r.title[:50]))
        print("   大小: %s 做种: %s 下载: %s" % (r.size, r.seeders, r.leechers))
        if tags:
            print("   标签: %s" % ' '.join(tags))
    
    print("-" * 50)
    print("搜索完成，找到 %d 个结果" % len(results))
    
    html_file = generate_html_report(keyword, results)
    print("\n结果已保存: %s" % html_file)
    print("正在打开浏览器...")
    webbrowser.open('file://' + html_file)

def generate_html_report(keyword, results):
    timestamp = subprocess.run(['date', '+%Y-%m-%d %H:%M:%S'], capture_output=True, text=True).stdout.strip()
    
    publishers = OrderedDict()
    for r in results:
        if r.publisher:
            publishers[r.publisher] = publishers.get(r.publisher, 0) + 1
    publishers_sorted = sorted(publishers.items(), key=lambda x: -x[1])
    
    rows_html = ""
    for idx, r in enumerate(results[:100]):
        resolutions = []
        if r.resolution:
            resolutions.append(r.resolution)
        
        # 使用已解析的 features
        features = list(r.features) if r.features else []
        # 确保 HDR/DV 也在 features 中
        if r.dv and "dv" not in features:
            features.insert(0, "dv")
        elif r.hdr and r.hdr not in features:
            features.insert(0, r.hdr)
        
        res_html = ""
        for x in resolutions:
            display = x.upper() if x == '4k' else x
            res_html += '<span>%s</span> ' % display
        
        feat_html = ""
        for x in features:
            display = x.upper() if x in ['dv', 'hdr', 'atmos'] else x
            display = display.replace('h.265', 'H.265').replace('h.264', 'H.264').replace('ddp5.1', 'DDP5.1')
            feat_html += '<span class="%s">%s</span> ' % (x, display)
        
        chinese_html = '<span class="yes">O</span>' if r.has_chinese else '<span class="no">-</span>'
        
        encoded_magnet = urllib.parse.quote(r.magnet, safe='')
        qbit_url = "http://localhost:8080/command?action=addUrl&urls=%s" % encoded_magnet
        
        title_display = escape_html(r.title[:60] + "..." if len(r.title) > 60 else r.title)
        source_display = r.source.upper() if r.source else ""
        publisher_display = escape_html(r.publisher) if r.publisher else ""
        
        rows_html += '            <tr data-title="%s" data-resolution="%s" data-features="%s" data-source="%s" data-publisher="%s" data-chinese="%s" data-seeders="%s">\n' % (
            escape_html(r.title.lower()), 
            r.resolution, 
            ' '.join(features),
            r.source, 
            r.publisher, 
            str(r.has_chinese).lower(), 
            r.seeders
        )
        rows_html += '                <td class="col-num">%d</td>\n' % (idx + 1)
        rows_html += '                <td class="col-title" title="%s">%s</td>\n' % (escape_html(r.title), title_display)
        rows_html += '                <td class="col-size">%s</td>\n' % escape_html(r.size)
        rows_html += '                <td class="col-seeders">%s</td>\n' % r.seeders
        rows_html += '                <td class="col-leechers">%s</td>\n' % r.leechers
        rows_html += '                <td class="col-resolution">%s</td>\n' % res_html.strip()
        rows_html += '                <td class="col-features">%s</td>\n' % feat_html.strip()
        rows_html += '                <td class="col-source"><span class="%s">%s</span></td>\n' % (r.source, source_display)
        rows_html += '                <td class="col-publisher">%s</td>\n' % publisher_display
        rows_html += '                <td class="col-chinese">%s</td>\n' % chinese_html
        rows_html += '                <td class="col-magnet">%s...</td>\n' % escape_html(r.magnet[:50])
        rows_html += '                <td class="col-actions">\n'
        rows_html += '                    <button class="btn-action btn-copy" onclick="copyMagnet(%d)">Copy</button>\n' % idx
        rows_html += '                    <a href="%s" target="_blank" class="btn-action">Open</a>\n' % escape_html(r.magnet)
        rows_html += '                    <a href="%s" target="_blank" class="btn-action btn-qbit">qBit</a>\n' % escape_html(qbit_url)
        rows_html += '                </td>\n'
        rows_html += '            </tr>\n'
    
    mags_list = []
    for r in results[:100]:
        mags_list.append('"' + r.magnet.replace('"', '\\"') + '"')
    mags = ', '.join(mags_list)
    
    result_count = len(results)
    display_count = min(result_count, 100)
    
    html_parts = []
    html_parts.append('<!DOCTYPE html>')
    html_parts.append('<html lang="zh-CN">')
    html_parts.append('<head>')
    html_parts.append('<meta charset="UTF-8">')
    html_parts.append('<title>UIndex: ')
    html_parts.append(escape_html(keyword))
    html_parts.append('</title>')
    html_parts.append('<style>')
    html_parts.append('* { margin: 0; padding: 0; box-sizing: border-box; }')
    html_parts.append('body { font-family: Arial; background: #1a1a2e; min-height: 100vh; padding: 20px; }')
    html_parts.append('.container { max-width: 100%; margin: 0 auto; background: #fff; border-radius: 16px; overflow: hidden; }')
    html_parts.append('.header { background: linear-gradient(135deg, #667eea, #764ba2); color: #fff; padding: 20px 30px; }')
    html_parts.append('.header h1 { font-size: 22px; margin-bottom: 6px; }')
    html_parts.append('.filter-bar { display: flex; gap: 10px; padding: 15px 20px; background: #f1f5f9; flex-wrap: wrap; align-items: flex-end; }')
    html_parts.append('.dropdown { position: relative; }')
    html_parts.append('.dropdown-btn { min-width: 90px; padding: 8px 10px; background: #fff; border: 2px solid #e2e8f0; border-radius: 6px; cursor: pointer; font-size: 12px; text-align: left; display: flex; justify-content: space-between; align-items: center; }')
    html_parts.append('.dropdown-btn:after { content: ""; border: 4px solid transparent; border-top-color: #64748b; margin-left: 8px; }')
    html_parts.append('.dropdown.open .dropdown-btn { border-color: #3b82f6; }')
    html_parts.append('.dropdown.open .dropdown-btn:after { border-top-color: #3b82f6; }')
    html_parts.append('.dropdown-menu { position: absolute; top: 100%; left: 0; right: 0; background: #fff; border: 2px solid #3b82f6; border-top: none; border-radius: 0 0 6px 6px; display: none; z-index: 100; max-height: 200px; overflow-y: auto; }')
    html_parts.append('.dropdown.open .dropdown-menu { display: block; }')
    html_parts.append('.dropdown-item { padding: 6px 10px; cursor: pointer; font-size: 12px; display: flex; align-items: center; gap: 6px; justify-content: space-between; }')
    html_parts.append('.dropdown-item:hover { background: #f1f5f9; }')
    html_parts.append('.dropdown-item input { margin: 0; }')
    html_parts.append('.dropdown-item span.count { font-size: 10px; color: #94a3b8; }')
    html_parts.append('.dropdown-item.checked { background: #dbeafe; color: #1e40af; font-weight: 600; }')
    html_parts.append('.dropdown-item.checked span.count { color: #1e40af; }')
    html_parts.append('.filter-input { padding: 8px 10px; border: 2px solid #e2e8f0; border-radius: 6px; min-width: 110px; font-size: 12px; }')
    html_parts.append('.filter-input:focus { border-color: #3b82f6; outline: none; }')
    html_parts.append('.btn-clear { padding: 8px 14px; background: #ef4444; color: #fff; border: none; border-radius: 6px; cursor: pointer; font-size: 12px; }')
    html_parts.append('.btn-clear:hover { background: #dc2626; }')
    html_parts.append('.result-count { padding: 8px 14px; background: #22c55e; color: #fff; border-radius: 6px; font-weight: 600; font-size: 13px; }')
    html_parts.append('.table-wrapper { overflow: auto; max-height: calc(100vh - 220px); position: relative; }')
    html_parts.append('table { width: auto; min-width: 100%; border-collapse: separate; border-spacing: 0; font-size: 13px; }')
    html_parts.append('thead { position: sticky; top: 0; background: #1e293b; color: #fff; z-index: 10; }')
    html_parts.append('th { padding: 10px 8px; text-align: left; font-size: 11px; text-transform: uppercase; white-space: nowrap; position: relative; }')
    html_parts.append('td { padding: 8px; border-bottom: 1px solid #f1f5f9; white-space: nowrap; }')
    html_parts.append('tr:hover { background: #f8fafc; }')
    html_parts.append('tr.hidden { display: none; }')
    html_parts.append('.col-num { min-width: 40px; width: 40px; text-align: center; color: #94a3b8; }')
    html_parts.append('.col-title { min-width: 200px; max-width: 400px; width: 250px; font-weight: 500; }')
    html_parts.append('.col-size { min-width: 70px; width: 70px; color: #3b82f6; }')
    html_parts.append('.col-seeders { min-width: 55px; width: 55px; color: #22c55e; font-weight: 700; }')
    html_parts.append('.col-leechers { min-width: 55px; width: 55px; color: #ef4444; }')
    html_parts.append('.col-resolution { min-width: 80px; width: 80px; }')
    html_parts.append('.col-resolution span, .col-features span, .col-source span { display: inline-block; padding: 2px 5px; border-radius: 3px; font-size: 10px; margin: 1px; }')
    html_parts.append('.col-resolution span { background: #dbeafe; color: #1e40af; }')
    html_parts.append('.col-features { min-width: 100px; width: 100px; }')
    html_parts.append('.col-features span { background: #fef3c7; color: #92400e; }')
    html_parts.append('.col-features span.dv { background: #dcfce7; color: #166534; }')
    html_parts.append('.col-source { min-width: 80px; width: 80px; }')
    html_parts.append('.col-source span { background: #e0e7ff; color: #4338ca; }')
    html_parts.append('.col-source span.webdl { background: #f3e8ff; color: #7c3aed; }')
    html_parts.append('.col-source span.bluray { background: #dcfce7; color: #166534; }')
    html_parts.append('.col-publisher { min-width: 80px; width: 80px; font-size: 11px; color: #64748b; }')
    html_parts.append('.col-chinese { min-width: 45px; width: 45px; text-align: center; }')
    html_parts.append('.col-chinese span { display: inline-block; width: 18px; height: 18px; line-height: 18px; border-radius: 50%; font-size: 10px; }')
    html_parts.append('.col-chinese span.yes { background: #22c55e; color: #fff; }')
    html_parts.append('.col-chinese span.no { background: #e2e8f0; color: #94a3b8; }')
    html_parts.append('.col-magnet { min-width: 70px; width: 70px; font-family: monospace; font-size: 9px; color: #64748b; }')
    html_parts.append('.col-actions { min-width: 75px; width: 75px; text-align: center; }')
    html_parts.append('.btn-action { display: inline-block; background: #f1f5f9; border: none; cursor: pointer; font-size: 11px; padding: 3px 5px; margin: 0 1px; border-radius: 3px; text-decoration: none; }')
    html_parts.append('.btn-action:hover { background: #e2e8f0; }')
    html_parts.append('.toast { position: fixed; top: 20px; right: 20px; background: #22c55e; color: #fff; padding: 10px 20px; border-radius: 8px; display: none; z-index: 1000; font-size: 13px; }')
    html_parts.append('.resize-handle { position: absolute; right: 0; top: 0; bottom: 0; width: 6px; cursor: col-resize; background: transparent; z-index: 20; }')
    html_parts.append('.resize-handle:hover, .resize-handle.active { background: rgba(59, 130, 246, 0.3); }')
    html_parts.append('th .resize-handle:hover, th .resize-handle.active { background: rgba(59, 130, 246, 0.5); }')
    html_parts.append('</style>')
    html_parts.append('</head>')
    html_parts.append('<body>')
    html_parts.append('<div class="toast" id="toast">已复制!</div>')
    html_parts.append('<div class="container">')
    html_parts.append('<div class="header">')
    html_parts.append('<h1>UIndex 搜索结果</h1>')
    html_parts.append('<p>关键词: %s | 时间: %s | 结果: %d</p>' % (escape_html(keyword), escape_html(timestamp), result_count))
    html_parts.append('</div>')
    html_parts.append('<div class="filter-bar">')
    
    html_parts.append('<div class="dropdown" id="resDrop">')
    html_parts.append('<button class="dropdown-btn" onclick="toggleDrop(this)">分辨率</button>')
    html_parts.append('<div class="dropdown-menu">')
    html_parts.append('<div class="dropdown-item" data-val="4k"><input type="checkbox"> 4K<span class="count"></span></div>')
    html_parts.append('<div class="dropdown-item" data-val="1080p"><input type="checkbox"> 1080p<span class="count"></span></div>')
    html_parts.append('<div class="dropdown-item" data-val="720p"><input type="checkbox"> 720p<span class="count"></span></div>')
    html_parts.append('<div class="dropdown-item" data-val="480p"><input type="checkbox"> 480p<span class="count"></span></div>')
    html_parts.append('</div>')
    html_parts.append('</div>')
    
    html_parts.append('<div class="dropdown" id="featDrop">')
    html_parts.append('<button class="dropdown-btn" onclick="toggleDrop(this)">特性</button>')
    html_parts.append('<div class="dropdown-menu">')
    html_parts.append('<div class="dropdown-item" data-val="dv"><input type="checkbox"> DV<span class="count"></span></div>')
    html_parts.append('<div class="dropdown-item" data-val="hdr"><input type="checkbox"> HDR<span class="count"></span></div>')
    html_parts.append('<div class="dropdown-item" data-val="h-265"><input type="checkbox"> H.265<span class="count"></span></div>')
    html_parts.append('<div class="dropdown-item" data-val="10bit"><input type="checkbox"> 10Bit<span class="count"></span></div>')
    html_parts.append('<div class="dropdown-item" data-val="ddp5-1"><input type="checkbox"> DDP5.1<span class="count"></span></div>')
    html_parts.append('<div class="dropdown-item" data-val="atmos"><input type="checkbox"> Atmos<span class="count"></span></div>')
    html_parts.append('</div>')
    html_parts.append('</div>')
    
    html_parts.append('<div class="dropdown" id="srcDrop">')
    html_parts.append('<button class="dropdown-btn" onclick="toggleDrop(this)">来源</button>')
    html_parts.append('<div class="dropdown-menu">')
    html_parts.append('<div class="dropdown-item" data-val="webdl"><input type="checkbox"> WEB-DL<span class="count"></span></div>')
    html_parts.append('<div class="dropdown-item" data-val="bluray"><input type="checkbox"> Bluray<span class="count"></span></div>')
    html_parts.append('<div class="dropdown-item" data-val="webrip"><input type="checkbox"> WEBRip<span class="count"></span></div>')
    html_parts.append('<div class="dropdown-item" data-val="remux"><input type="checkbox"> REMUX<span class="count"></span></div>')
    html_parts.append('</div>')
    html_parts.append('</div>')
    
    html_parts.append('<div class="dropdown" id="pubDrop">')
    html_parts.append('<button class="dropdown-btn" onclick="toggleDrop(this)">发布者</button>')
    html_parts.append('<div class="dropdown-menu">')
    for pub, count in publishers_sorted[:15]:
        html_parts.append('<div class="dropdown-item" data-val="%s"><input type="checkbox"> %s<span class="count">(%d)</span></div>' % (pub, pub, count))
    html_parts.append('</div>')
    html_parts.append('</div>')
    
    html_parts.append('<div class="dropdown" id="chDrop">')
    html_parts.append('<button class="dropdown-btn" onclick="toggleDrop(this)">中字</button>')
    html_parts.append('<div class="dropdown-menu">')
    html_parts.append('<div class="dropdown-item" data-val="true"><input type="checkbox"> 有<span class="count"></span></div>')
    html_parts.append('<div class="dropdown-item" data-val="false"><input type="checkbox"> 无<span class="count"></span></div>')
    html_parts.append('</div>')
    html_parts.append('</div>')
    
    html_parts.append('<input type="text" class="filter-input" id="filterTitle" placeholder="标题搜索..." oninput="filterT()">')
    html_parts.append('<input type="number" class="filter-input" id="filterSeeders" placeholder="做种>=" style="width:85px" oninput="filterT()">')
    html_parts.append('<button class="btn-clear" onclick="clearFilters()">清空</button>')
    html_parts.append('<div class="result-count">显示: <span id="visibleCount">%d</span></div>' % display_count)
    
    html_parts.append('</div>')
    html_parts.append('<div class="table-wrapper">')
    html_parts.append('<table id="resultsTable">')
    html_parts.append('<thead>')
    html_parts.append('<tr>')
    html_parts.append('<th class="col-num">#<div class="resize-handle"></div></th>')
    html_parts.append('<th class="col-title">标题<div class="resize-handle"></div></th>')
    html_parts.append('<th class="col-size">大小<div class="resize-handle"></div></th>')
    html_parts.append('<th class="col-seeders">做种<div class="resize-handle"></div></th>')
    html_parts.append('<th class="col-leechers">下载<div class="resize-handle"></div></th>')
    html_parts.append('<th class="col-resolution">分辨率<div class="resize-handle"></div></th>')
    html_parts.append('<th class="col-features">特性<div class="resize-handle"></div></th>')
    html_parts.append('<th class="col-source">来源<div class="resize-handle"></div></th>')
    html_parts.append('<th class="col-publisher">发布者<div class="resize-handle"></div></th>')
    html_parts.append('<th class="col-chinese">中字<div class="resize-handle"></div></th>')
    html_parts.append('<th class="col-magnet">链接<div class="resize-handle"></div></th>')
    html_parts.append('<th class="col-actions">操作</th>')
    html_parts.append('</tr>')
    html_parts.append('</thead>')
    html_parts.append('<tbody id="resultsBody">')
    html_parts.append(rows_html)
    html_parts.append('</tbody>')
    html_parts.append('</table>')
    html_parts.append('</div>')
    html_parts.append('</div>')
    html_parts.append('<script>')
    html_parts.append('var mags = [%s];' % mags)
    html_parts.append('var filters = { res: [], feat: [], src: [], pub: [], ch: [] };')
    html_parts.append('function toast(msg) { var t = document.getElementById("toast"); t.textContent = msg; t.style.display = "block"; setTimeout(function() { t.style.display = "none"; }, 2000); }')
    html_parts.append('function copyMagnet(i) { var rows = document.querySelectorAll("#resultsBody tr:not(.hidden)"); if (rows[i]) { navigator.clipboard.writeText(rows[i].dataset.m).then(function() { toast("已复制!"); }).catch(function() { toast("失败"); }); } }')
    html_parts.append('function toggleDrop(btn) { var drop = btn.parentElement; var was = drop.classList.contains("open"); document.querySelectorAll(".dropdown").forEach(function(d) { d.classList.remove("open"); }); if (!was) drop.classList.add("open"); }')
    html_parts.append('document.querySelectorAll(".dropdown-item").forEach(function(item) {')
    html_parts.append('  item.addEventListener("click", function(e) {')
    html_parts.append('    e.stopPropagation();')
    html_parts.append('    var cb = this.querySelector("input");')
    html_parts.append('    cb.checked = !cb.checked;')
    html_parts.append('    this.classList.toggle("checked", cb.checked);')
    html_parts.append('    var val = this.getAttribute("data-val");')
    html_parts.append('    var dropId = this.parentElement.parentElement.id;')
    html_parts.append('    var type = dropId.replace("Drop", "");')
    html_parts.append('    if (cb.checked) {')
    html_parts.append('      if (filters[type].indexOf(val) === -1) filters[type].push(val);')
    html_parts.append('    } else {')
    html_parts.append('      filters[type] = filters[type].filter(function(v) { return v !== val; });')
    html_parts.append('    }')
    html_parts.append('    filterT();')
    html_parts.append('  });')
    html_parts.append('});')
    html_parts.append('function hasAny(arr, text) { if (!arr.length) return true; for (var i = 0; i < arr.length; i++) { if (text.indexOf(arr[i]) !== -1) return true; } return false; }')
    html_parts.append('function clearFilters() { filters = { res: [], feat: [], src: [], pub: [], ch: [] }; document.querySelectorAll(".dropdown-item input").forEach(function(cb) { cb.checked = false; cb.parentElement.classList.remove("checked"); }); document.getElementById("filterTitle").value = ""; document.getElementById("filterSeeders").value = ""; filterT(); }')
    html_parts.append('function filterT() {')
    html_parts.append('var t = document.getElementById("filterTitle").value.toLowerCase();')
    html_parts.append('var sd = parseInt(document.getElementById("filterSeeders").value) || 0;')
    html_parts.append('var rows = document.querySelectorAll("#resultsBody tr");')
    html_parts.append('var v = 0;')
    html_parts.append('for (var i = 0; i < rows.length; i++) {')
    html_parts.append('var row = rows[i];')
    html_parts.append('var show = true;')
    html_parts.append('if (t && row.dataset.title.indexOf(t) === -1) show = false;')
    html_parts.append('if (!hasAny(filters.res, row.dataset.resolution)) show = false;')
    html_parts.append('if (!hasAny(filters.feat, row.dataset.features)) show = false;')
    html_parts.append('if (!hasAny(filters.src, row.dataset.source)) show = false;')
    html_parts.append('if (!hasAny(filters.pub, row.dataset.publisher)) show = false;')
    html_parts.append('if (filters.ch.length) { var hc = row.dataset.chinese; if (filters.ch.indexOf(hc) === -1) show = false; }')
    html_parts.append('if (parseInt(row.dataset.seeders) < sd) show = false;')
    html_parts.append('if (show) { row.classList.remove("hidden"); v++; } else { row.classList.add("hidden"); }')
    html_parts.append('}')
    html_parts.append('document.getElementById("visibleCount").textContent = v;')
    html_parts.append('}')
    html_parts.append('document.addEventListener("click", function(e) { if (!e.target.closest(".dropdown")) document.querySelectorAll(".dropdown").forEach(function(d) { d.classList.remove("open"); }); });')
    
    html_parts.append('var isResizing = false;')
    html_parts.append('var currentHandle = null;')
    html_parts.append('var startX = 0;')
    html_parts.append('var startWidth = 0;')
    html_parts.append('document.querySelectorAll(".resize-handle").forEach(function(handle) {')
    html_parts.append('  handle.addEventListener("mousedown", function(e) {')
    html_parts.append('    isResizing = true;')
    html_parts.append('    currentHandle = handle;')
    html_parts.append('    startX = e.pageX;')
    html_parts.append('    var th = handle.parentElement;')
    html_parts.append('    startWidth = th.offsetWidth;')
    html_parts.append('    handle.classList.add("active");')
    html_parts.append('    e.preventDefault();')
    html_parts.append('  });')
    html_parts.append('});')
    html_parts.append('document.addEventListener("mousemove", function(e) {')
    html_parts.append('  if (!isResizing || !currentHandle) return;')
    html_parts.append('  var th = currentHandle.parentElement;')
    html_parts.append('  var diff = e.pageX - startX;')
    html_parts.append('  var newWidth = startWidth + diff;')
    html_parts.append('  if (newWidth > 30) { th.style.width = newWidth + "px"; th.style.minWidth = newWidth + "px"; }')
    html_parts.append('});')
    html_parts.append('document.addEventListener("mouseup", function() {')
    html_parts.append('  if (currentHandle) currentHandle.classList.remove("active");')
    html_parts.append('  isResizing = false;')
    html_parts.append('  currentHandle = null;')
    html_parts.append('});')
    
    html_parts.append('var trs = document.querySelectorAll("#resultsBody tr");')
    html_parts.append('for (var i = 0; i < trs.length; i++) { trs[i].dataset.m = mags[i] || ""; }')
    html_parts.append('</script>')
    html_parts.append('</body>')
    html_parts.append('</html>')
    
    html = '\n'.join(html_parts)
    
    safe_keyword = re.sub(r'[^a-zA-Z0-9\u4e00-\u9fff]', '_', keyword)[:30]
    html_file = HTML_DIR + "/uindex_" + safe_keyword + ".html"
    
    with open(html_file, 'w', encoding='utf-8') as f:
        f.write(html)
    
    return html_file

if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("用法: ./uindex-search.sh <关键词> [分类]")
        sys.exit(1)
    
    keyword = sys.argv[1]
    category = sys.argv[2] if len(sys.argv) > 2 else '0'
    
    search_uindex(keyword, category)
