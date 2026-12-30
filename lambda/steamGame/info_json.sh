#!/bin/bash

cd `dirname ${BASH_SOURCE:-$0}`

export LANG='C.UTF-8'
export LC_ALL='C.UTF-8'
export LC_MESSAGES='C.UTF-8'

TMP_PAGE_FILE=/tmp/tmp.json
HIST_FILE=/tmp/$(pwd | sed 's/\//./g').hist
STEAM_SEARCH_STR="https://store.steampowered.com/api/storesearch/?l=japanese&cc=jp&term="
UA_OPTION="User-Agent: Mozilla/5.0 (Macintosh; Intel Mac OS X 10_14_5) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/74.0.3729.169 Safari/537.36"
METACRITIC_STR="https://www.metacritic.com"


PARAMS=(`echo ${REQUEST_URI} | awk 'BEGIN { FS="?" ; } { print $2 }' | awk 'BEGIN { FS="&" ; } { print $1 }'`)
PARAM_KEY=`echo ${PARAMS[0]} | awk 'BEGIN { FS="=" ; } { print $1 }'`
PARAM_VAL=`echo ${PARAMS[0]} | awk 'BEGIN { FS="=" ; } { print $2 }'`

#echo "Content-type: application/json; charset=utf-8"
#echo ""

if [ "${PARAM_KEY}" != "title" ] ; then
    #echo "<p><b><font color=\"red\">Insufficient parameters.</font></b></p>"
    echo "{\"error\":\"Insufficient parameters.\"}"
    exit 0
fi

if [ "${IS_LAMBDA}" != "" ] ; then
    INPUT_STR=`echo ${PARAM_VAL} | python uridecode.py | tr "A-Z" "a-z" | sed 's/+/ /g'`
else
    INPUT_STR=`echo ${PARAM_VAL} | nkf --url-input -W | tr "A-Z" "a-z" | sed 's/+/ /g'`
fi
#echo "<!-- input string = ${INPUT_STR} -->"

if [ "${INPUT_STR}" = "" ] ; then
    #echo "<p><b><font color=\"red\">Information was not input.</font></b></p>"
    echo "{\"error\":\"Information was not input.\"}"
    exit 0
fi


expr "${INPUT_STR}" + 1 >/dev/null 2>&1
if [ $? -lt 2 ] ; then
    # make link url from AppId
    STEAM_LINK="\"https://store.steampowered.com/app/${INPUT_STR}/\""
elif echo ${INPUT_STR} | grep -E '^https://store.steampowered.com/app/[0-9]+' >/dev/null 2>&1 ; then
    # input steam url
    STEAM_LINK=\"`echo ${INPUT_STR} | sed -e 's/\?[^\/]*$//g'`\"
else
    # search a steam page by the steam store search api
    QUERY=`python -c "import sys,urllib.parse; print(urllib.parse.quote(sys.argv[1]))" "${INPUT_STR}"`
    #echo "<!-- steam search query = ${QUERY} -->"
    SEARCH_URL="${STEAM_SEARCH_STR}${QUERY}"
    curl -sS "${SEARCH_URL}" > ${TMP_PAGE_FILE}
    APP_ID=`python -c "import sys,json; d=json.load(sys.stdin); print(d['items'][0]['id'] if d.get('items') else '')" < ${TMP_PAGE_FILE}`
    if [ -z "${APP_ID}" ] ; then
        echo "{\"error\":\"No steam app matched the query.\"}"
        exit 0
    fi
    STEAM_LINK="\"https://store.steampowered.com/app/${APP_ID}/\""
fi

URL=`echo ${STEAM_LINK} | awk 'BEGIN { FS="\""; } { print $2 }'`
URL="${URL}?cc=JP"
#echo "<!-- steam url = ${URL} -->"
#echo "<!-- steam page status"
STATUS=`curl -L -H 'Accept-Language: ja,en-US;q=0.8,en;q=0.6' ${URL} -o ${TMP_PAGE_FILE} -w '%{http_code}\n' -H 'Cookie: mature_content=1; birthtime=444927601; timezoneOffset=32400,0;' 2>/dev/null`
#echo ${STATUS}
#echo "-->"
if [ "${STATUS}" != "200" ] ; then
    #echo "<p><b><font color=\"red\">Can not open a steam page.</font></b></p>"
    echo "{\"error\":\"Can not open a steam page.\",\"search_result\":`cat ${TMP_PAGE_FILE} | tr -d '\n'`}"
    exit 0
fi

# save app id for the steam store api and the steamdb link
APP_ID=`echo ${STEAM_LINK} | awk 'BEGIN { FS="/"; } { print $5 }' | tr -d '"'`
#echo "<!-- app_id = ${APP_ID} -->"

# get some params by a steam page
DISPLAY_TITLE=`cat ${TMP_PAGE_FILE} | grep "apphub_AppName" | head -n 1 | sed 's/.*\">//g' | sed 's/<.*//g' | sed 's/[®™]//g' | sed -e 's/&trade;//g' | sed -e 's/amp;//g'`
if [ "${STATUS}" == "200" -a "${DISPLAY_TITLE}" = "" ] ; then
    # avoid the OMAKUNI
    URL=`echo ${STEAM_LINK} | awk 'BEGIN { FS="\""; } { print $2 }'`
    URL="${URL}?cc=us"
    #echo "<!-- steam url = ${URL} (avoid the OMAKUNI) -->"
    #echo "<!-- steam page status"
    STATUS=`curl -H 'Accept-Language: ja,en-US;q=0.8,en;q=0.6' ${URL} -o ${TMP_PAGE_FILE} -w '%{http_code}\n' -H 'Cookie: mature_content=1; birthtime=444927601; timezoneOffset=32400,0;' 2>/dev/null`
    #echo ${STATUS}
    #echo "-->"
    DISPLAY_TITLE=`cat ${TMP_PAGE_FILE} | grep "apphub_AppName" | sed 's/.*\">//g' | sed 's/<.*//g' | sed 's/[®™]//g' | sed -e 's/&trade;//g' | sed -e 's/amp;//g'`
    #if [ "${STATUS}" != "200" -o "${DISPLAY_TITLE}" != "" ] ; then
    #    echo "<p><b><font color=\"red\">This page have OMAKUNI in Japan.</font></b></p>"
    #fi
fi
#echo "<!-- display title = ${DISPLAY_TITLE} -->"
if [ "${STATUS}" == "200" -a "${DISPLAY_TITLE}" = "" ] ; then
    #echo "<p><b><font color=\"red\">Can not open a steam page.</font></b></p>"
    echo "{\"error\":\"Can not open a steam page.\"}"
    exit 0
fi
DATE=`cat ${TMP_PAGE_FILE} | grep "class=\"date\"" | sed 's/.*\">//g' | sed 's/日//g' | sed 's/<.*//g' | sed 's/年/\//g' | sed 's/月/\//g' | sed 's/\/$//g'`
HEADER_IMG=`grep -oE 'https://[^"]+/header[^"]*\.jpg' ${TMP_PAGE_FILE} | head -n 1`

GENRE=`cat ${TMP_PAGE_FILE} | grep "://store.steampowered.com/genre/" | grep -v "popup_menu_item" | grep -v "&gt; <a" | tail -n 1 | sed 's/<[^a\"]*> *//g' | sed 's/<[^>]*>//g' | tr -d "[:blank:]"`
GENRE=`echo ${GENRE} | sed 's/カジュアル//g' | sed 's/独立系開発会社//g' | sed 's/早期アクセス//g' | sed 's/MM（MassivelyMultiplayer）//g' | sed 's/アクションRPG/ARPG/g' | sed 's/シミュレーションRPG/SRPG/g' | sed 's/ハックアンドスラッシュ/ハクスラ/g' | sed 's/アクション/ACT/g' | sed 's/シューティング/STG/g' | tr -d '\r' | sed -E 's/,+/,/g' | sed -E 's/(^,|,$)//g' | sed 's/,/\//g' | sed 's/ACT\/RPG/ARPG/g'`
[ "${GENRE}" == "" ] && GENRE="ACT"

REVIEWS=`cat ${TMP_PAGE_FILE} | grep "game_review_summary" | grep "description" | tail -n 1 | sed 's/.*\">//g' | sed 's/<.*//g'`
echo ${REVIEWS} | grep "ユーザーレビュー" >/dev/null 2>&1 && REVIEWS=""
DEVELOPER=`cat ${TMP_PAGE_FILE} | grep "?developer=" | grep -v "/linkfilter/" | head -n 1 | sed 's/[^,]*\">//g' | sed 's/<.*//g' | sed -e 's/amp;//g'`
DEVELOPER_LINK=`cat ${TMP_PAGE_FILE} | grep "?developer=" | grep -v "/linkfilter" | head -n 1 | sed 's/[^,]*href=//g' | sed 's/>.*//g' | sed "s/ .*//g"`
if [ "${DEVELOPER}" = "" ] ; then
    DEVELOPER=`cat ${TMP_PAGE_FILE} | grep "/developer/" | grep -v "/linkfilter/" | head -n 1 | sed 's/[^,]*\">//g' | sed 's/<.*//g' | sed -e 's/amp;//g'`
    DEVELOPER_LINK=`cat ${TMP_PAGE_FILE} | grep "/developer/" | grep -v "/linkfilter/" | head -n 1 | sed 's/[^,]*href=//g' | sed 's/>.*//g' | sed "s/ .*//g"`
fi
if [ "${DEVELOPER}" = "" ] ; then
    DEVELOPER=`cat ${TMP_PAGE_FILE} | grep "/curator/" | grep -v "/linkfilter/" | head -n 1 | sed 's/[^,]*\">//g' | sed 's/<.*//g' | sed -e 's/amp;//g'`
    DEVELOPER_LINK=`cat ${TMP_PAGE_FILE} | grep "/curator/" | grep -v "/linkfilter/" | head -n 1 | sed 's/[^,]*href=//g' | sed 's/>.*//g' | sed "s/ .*//g"`
fi
# The link sits in the game_area_metalink element, whose lines differ between
# pages, so metacritic.py reads the element as a whole. "-" means the element is
# there without a link: the page says the game has no Metacritic entry.
META_LINK=`python metacritic.py metalink < ${TMP_PAGE_FILE}`

# get the price, the english name and the release year by the steam store api
DB_LINK="\"https://steamdb.info/app/${APP_ID}/?cc=jp\""
curl -sS "https://store.steampowered.com/api/appdetails?appids=${APP_ID}&cc=jp&l=english&filters=basic,price_overview,release_date" > ${TMP_PAGE_FILE}
APP_DETAILS=`python app_details.py ${APP_ID} < ${TMP_PAGE_FILE}`
PRICE_STR=`echo "${APP_DETAILS}" | sed -n 1p`
ENGLISH_TITLE=`echo "${APP_DETAILS}" | sed -n 2p`
RELEASE_YEAR=`echo "${APP_DETAILS}" | sed -n 3p`
if [ "${PRICE_STR}" = "Free" ] ; then
    DB_LINK=""
fi


if [ "${META_LINK}" = "-" ] ; then
    # the page has the element without a link, so there is nothing to read
    METASCORE_STR="-"
elif [ "${META_LINK}" = "" ] ; then
    # search a metacritic page with the same title
    SEARCH_TITLE=${ENGLISH_TITLE:-${DISPLAY_TITLE}}
    URL="${METACRITIC_STR}/search/`python metacritic.py query "${SEARCH_TITLE}"`/?page=1&category=13"
    curl -L "${URL}" -H "${UA_OPTION}" 2>/dev/null > ${TMP_PAGE_FILE}
    GAME_PATH=`python metacritic.py search "${SEARCH_TITLE}" "${RELEASE_YEAR}" < ${TMP_PAGE_FILE}`
    if [ "${GAME_PATH}" != "" ] ; then
        META_LINK="\"${METACRITIC_STR}${GAME_PATH}\""
    else
        METASCORE_STR="-"
    fi
else
    # the link on the steam page redirects to the page of the game
    META_LINK="\"${META_LINK}\""
    URL=`echo ${META_LINK} | awk 'BEGIN { FS="\""; } { print $2 }'`
    GAME_URL=`curl -L ${URL} -H "${UA_OPTION}" -o /dev/null -w '%{url_effective}' 2>/dev/null`
    GAME_PATH=`python metacritic.py path "${GAME_URL}"`
fi
if [ "${METASCORE_STR}" != "-" ] ; then
    METASCORE_STR=""
    if [ "${GAME_PATH}" != "" ] ; then
        # get the two scores for pc from the metacritic
        curl -L "${METACRITIC_STR}${GAME_PATH}critic-reviews/?platform=pc" -H "${UA_OPTION}" 2>/dev/null > ${TMP_PAGE_FILE}
        META_SCORE=`python metacritic.py score Metascore < ${TMP_PAGE_FILE}`
        curl -L "${METACRITIC_STR}${GAME_PATH}user-reviews/?platform=pc" -H "${UA_OPTION}" 2>/dev/null > ${TMP_PAGE_FILE}
        USER_SCORE=`python metacritic.py score "User score" < ${TMP_PAGE_FILE}`
        if [ "${META_SCORE}" != "" -a "${USER_SCORE}" != "" ] ; then
            METASCORE_STR=${META_SCORE}/${USER_SCORE}
        fi
    fi
fi


rm -rf ${TMP_PAGE_FILE}


# formatted output
echo "{"
echo -n "\"title\":\""
echo -n ${DISPLAY_TITLE}
echo "\","
echo "\"steam_url\":${STEAM_LINK},"
echo "\"header_img\":\"${HEADER_IMG}\","
echo "\"date\":\"${DATE}\","
echo "\"genre\":\"${GENRE}\","
echo "\"metascore\":\"${METASCORE_STR}\","
if [ "${META_LINK}" != "" ] ; then
    echo "\"metacritics_url\":${META_LINK},"
else
    echo "\"metacritics_url\":\"\","
fi
echo "\"reviews\":\"${REVIEWS}\","
echo "\"price\":\"${PRICE_STR}\","
if [ "${DB_LINK}" != "" ] ; then
    echo "\"steamdb_url\":${DB_LINK},"
else
    echo "\"steamdb_url\":\"\","
fi
echo -n "\"developer\":\""
echo -n ${DEVELOPER}
echo "\","
if [ "${DEVELOPER_LINK}" != "" ] ; then
    echo "\"developer_url\":$DEVELOPER_LINK"
else
    echo "\"developer_url\":\"\""
fi
echo "}"
