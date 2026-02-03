#!/bin/bash
# UIndex 智能搜索 - 先查 TMDB 再决定搜索策略
# 用法: ./uindex-smart-search.sh "<中文片名> <季数>"
# 示例: ./uindex-smart-search.sh "辐射" 2

CYAN='\033[0;36m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[✓]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[!]${NC} $1"; }

# TMDB API Key - OpenClaw 会自动从 skills.entries.uindex.apiKey 注入为环境变量
# 也可以从 .env 文件读取作为备用
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="${SCRIPT_DIR}/.env"

if [ -z "$TMDB_API_KEY" ] && [ -f "$CONFIG_FILE" ]; then
    TMDB_API_KEY=$(grep "^TMDB_API_KEY=" "$CONFIG_FILE" | cut -d'=' -f2 | tr -d '"' | tr -d "'")
fi

# 中英文翻译
TRANSLATIONS=(
    "辐射:Fallout"
    "流浪地球:The Wandering Earth"
    "沙丘:Dune"
    "沙丘2:Dune Part Two"
    "奥本海默:Oppenheimer"
    "灌篮高手:Slam Dunk"
    "复仇者联盟:Avengers"
    "美国末日:The Last of Us"
    "最后生还者:The Last of Us"
    "小丑:Joker"
    "泰坦尼克号:Titanic"
    "阿凡达:Avatar"
    "速度与激情:Fast Furious"
    "蜘蛛侠:Spider-Man"
    "蝙蝠侠:Batman"
    "疯狂动物城:Zootopia"
)

# 翻译片名
translate_title() {
    local title="$1"
    for item in "${TRANSLATIONS[@]}"; do
        local chinese=$(echo "$item" | cut -d':' -f1)
        local english=$(echo "$item" | cut -d':' -f2-)
        if echo "$title" | grep -qi "$chinese"; then
            echo "$english"
            return 0
        fi
    done
    
    # 硬编码列表未匹配，通过 TMDB API 查询
    english_title=$(get_english_title "$title")
    if [ -n "$english_title" ]; then
        echo "$english_title"
    else
        echo "$title"
    fi
}

# 通过 TMDB API 将中文片名转换为英文片名
get_english_title() {
    local chinese_title="$1"
    
    if [ -z "$TMDB_API_KEY" ]; then
        echo ""
        return 1
    fi
    
    # TMDB v4 API 需要通过 Header 传递 Bearer Token
    search_result=$(curl -s -H "Authorization: Bearer ${TMDB_API_KEY}" \
        "https://api.themoviedb.org/3/search/tv?query=$(echo "$chinese_title" | sed 's/ /%20/g')&language=zh-CN" 2>/dev/null) || echo ""
    
    # 解析返回结果
    # 优先获取 original_name（原始名称，通常是英文）
    english_title=$(echo "$search_result" | grep -oE '"original_name":"[^"]*"' | head -1 | sed 's/"original_name":"//' | sed 's/"//')
    
    if [ -z "$english_title" ]; then
        echo ""
        return 1
    fi
    
    echo "$english_title"
}

# 查询 TMDB
query_tmdb() {
    local show_name="$1"
    local season_num="$2"
    
    if [ -z "$TMDB_API_KEY" ]; then
        echo ""
        return 1
    fi
    
    # TMDB v4 API 需要通过 Header 传递 Bearer Token
    search_result=$(curl -s -H "Authorization: Bearer ${TMDB_API_KEY}" \
        "https://api.themoviedb.org/3/search/tv?query=$(echo "$show_name" | sed 's/ /%20/g')" 2>/dev/null) || echo ""
    
    show_id=$(echo "$search_result" | grep -oE '"id":[0-9]+' | head -1 | grep -oE '[0-9]+') || ""
    
    if [ -z "$show_id" ]; then
        echo ""
        return 1
    fi
    
    season_result=$(curl -s -H "Authorization: Bearer ${TMDB_API_KEY}" \
        "https://api.themoviedb.org/3/tv/${show_id}/season/${season_num}" 2>/dev/null) || echo ""
    
    # 获取最后一集的播出日期
    last_air_date=$(echo "$season_result" | grep -oE '"air_date":"[^"]*"' | tail -1 | sed 's/"air_date":"//' | sed 's/"//')
    episode_count=$(echo "$season_result" | grep -oE '"episode_number":[0-9]+' | wc -l)
    
    echo "${show_id}|${last_air_date}|${episode_count}"
}

# 判断季是否完结
# 逻辑：根据最后一集播出日期判断
# 如果最后一集播出日期比当前时间晚3天以上，认为未完结
is_season_complete() {
    local last_air_date="$1"
    local episode_count="$2"
    
    # 没有播出日期或没有集数，认为未完结
    [ -z "$last_air_date" ] || [ "$episode_count" = "0" ] && return 1
    
    # 解析最后一集播出日期
    last_year=$(echo "$last_air_date" | cut -d'-' -f1)
    last_month=$(echo "$last_air_date" | cut -d'-' -f2)
    last_day=$(echo "$last_air_date" | cut -d'-' -f3)
    
    # 转换为时间戳
    last_ts=$(date -j -f "%Y-%m-%d" "${last_year}-${last_month}-${last_day}" "+%s" 2>/dev/null) || return 1
    now_ts=$(date "+%s")
    
    # 计算天数差
    diff_days=$(( (now_ts - last_ts) / 86400 ))
    
    # 如果最后一集播出日期在3天前或更早，认为已完结
    # 反之（晚于3天），认为未完结（还在播出中）
    [ "$diff_days" -ge 3 ] && return 0 || return 1
}

# 逐集搜索
search_by_episode() {
    local english_title="$1"
    local season_num="$2"
    local max_episode="$3"
    
    cd /Users/pcr/.openclaw/workspace/skills/uindex
    
    for ep in $(seq 1 $max_episode); do
        ep_num=$(printf "%02d" $ep)
        search_term="$english_title S0${season_num}E${ep_num}"
        
        echo ""
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        echo -e "  📺 第 ${ep} 集"
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        
        ./scripts/uindex-search.sh "$search_term" 2
    done
}

# 搜索完整季
search_full_season() {
    local english_title="$1"
    local season_num="$2"
    
    cd /Users/pcr/.openclaw/workspace/skills/uindex
    ./scripts/uindex-search.sh "$english_title" 2
}

# 智能搜索
smart_search() {
    local chinese_title="$1"
    local season_num="${2:-1}"
    
    echo ""
    echo "═══════════════════════════════════════"
    echo -e "${CYAN}  UIndex 智能搜索${NC}"
    echo "═══════════════════════════════════════"
    echo ""
    echo -e "${CYAN}中文片名:${NC} $chinese_title"
    echo -e "${CYAN}季数:${NC} $season_num"
    echo ""
    
    english_title=$(translate_title "$chinese_title")
    echo -e "${GREEN}🎬 英文片名:${NC} $english_title"
    echo ""
    
    tmdb_info=$(query_tmdb "$english_title" "$season_num")
    
    season_complete=false
    episode_count=8  # 默认集数
    if [ -n "$tmdb_info" ]; then
        air_date=$(echo "$tmdb_info" | cut -d'|' -f2)
        episode_count=$(echo "$tmdb_info" | cut -d'|' -f3)
        
        if is_season_complete "$air_date" "$episode_count"; then
            season_complete=true
            log_success "✅ 季已完结，搜索完整季资源"
        else
            log_warn "⏳ 季未完结，按集数顺序逐集搜索"
        fi
        
        echo ""
        echo -e "${CYAN}TMDB 信息:${NC}"
        echo "  播出日期: ${air_date:-未知}"
        echo "  集数: ${episode_count:-未知}"
    else
        echo -e "${YELLOW}⚠️ 无 TMDB 信息，默认按完结处理${NC}"
        season_complete=true
    fi
    
    echo ""
    echo "═══════════════════════════════════════"
    echo -e "${CYAN}  搜索结果${NC}"
    echo "═══════════════════════════════════════"
    
    if [ "$season_complete" = true ]; then
        # 完结的季：搜索完整季
        search_full_season "$english_title" "$season_num"
    else
        # 未完结的季：按集数顺序逐集搜索
        search_by_episode "$english_title" "$season_num" "${episode_count:-8}"
    fi
}

main() {
    local title="$1"
    local season="$2"
    
    if [ -z "$title" ]; then
        echo "用法: $0 <中文片名> [季数]"
        echo "示例: $0 \"辐射\" 2"
        exit 1
    fi
    
    smart_search "$title" "${season:-1}"
}

main "$@"
