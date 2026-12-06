#!/usr/bin/env python3
"""
Builds android/app/src/main/assets/sorting.json: the dictionary the Android app uses to sort provider categories into
folders (Movies / TV Shows: Countries › country, Genres, Sports, Streaming services, 4K & 3D). Written by Claude from
its own knowledge (3.22, Sunny: no outside AI, no keys). Edit the lists below and run:  python3 android/sorting_dictionary.py
Keys are lowercase, accents removed, words separated by single spaces (the app normalises names the same way).
"""
import json, os, unicodedata

def norm(s):
    s = unicodedata.normalize("NFKD", s.lower())
    s = "".join(c for c in s if not unicodedata.combining(c))
    out, word = [], ""
    for c in s:
        if c.isalnum() or c == "+":
            word += c
        else:
            if word: out.append(word)
            word = ""
    if word: out.append(word)
    return " ".join(w.rstrip("+") or w for w in out)

# ---------------------------------------------------------------------------------------------------------------
# Places: folder name -> words and phrases (country names in English and their own languages, demonyms, languages,
# dialects, film industries, common codes that are safe as whole words). Folder names match the EPG's (Matcher.kt).
PLACES = {
 "USA": "usa,united states,america,american,estados unidos,etats unis,vereinigte staaten,hollywood",
 "UK": "uk,united kingdom,britain,great britain,british,england,english uk,scotland,scottish,wales,welsh,northern ireland",
 "Canada": "canada,canadian,canadien,canadienne",
 "Quebec": "quebec,quebecois,quebecoise,quebecer",
 "Australia": "australia,australian,aussie",
 "New Zealand": "new zealand,kiwi,maori",
 "Ireland": "ireland,irish,eire,gaeilge",
 "India": "india,indian,bharat,hindustan,hindi,urdu hindi,punjabi,panjabi,tamil,telugu,kannada,malayalam,marathi,gujarati,"
          "odia,oriya,assamese,bhojpuri,rajasthani,haryanvi,konkani,tulu,sindhi india,bollywood,tollywood,kollywood,"
          "mollywood,sandalwood,pollywood,desi,hindi dubbed,south indian,south dubbed",
 "Pakistan": "pakistan,pakistani,urdu,lollywood,pashto pakistan,sindhi,saraiki,balochi",
 "Bangladesh": "bangladesh,bangladeshi,bangla,bengali,dhallywood",
 "Sri Lanka": "sri lanka,sri lankan,sinhala,sinhalese,lankan",
 "Nepal": "nepal,nepali,nepalese",
 "Afghanistan": "afghanistan,afghan,afghani,pashto,pushto,dari",
 "Iran": "iran,iranian,persian,farsi,parsi",
 "Kurdish": "kurdish,kurdistan,kurdi,kurmanji,sorani",
 "Arabic": "arabic,arab,arabia,arabe,arabi,khaleeji,middle east,levantine,maghreb,maghrebi,arabic dubbed,ramadan,ramadan series,ramadhan,musalsalat",
 "Saudi Arabia": "saudi,saudi arabia,ksa",
 "Egypt": "egypt,egyptian,masri,misr",
 "Lebanon": "lebanon,lebanese",
 "Syria": "syria,syrian",
 "Iraq": "iraq,iraqi",
 "Jordan": "jordan,jordanian",
 "Palestine": "palestine,palestinian",
 "Kuwait": "kuwait,kuwaiti",
 "Qatar": "qatar,qatari",
 "Bahrain": "bahrain,bahraini",
 "Oman": "oman,omani",
 "Yemen": "yemen,yemeni",
 "UAE": "uae,emirates,emirati,united arab emirates,dubai,abu dhabi",
 "Morocco": "morocco,moroccan,maroc,marocain,darija",
 "Algeria": "algeria,algerian,algerie,algerien",
 "Tunisia": "tunisia,tunisian,tunisie,tunisien",
 "Libya": "libya,libyan",
 "Sudan": "sudan,sudanese",
 "Israel": "israel,israeli,hebrew,ivrit",
 "Turkey": "turkey,turkish,turkiye,turk,turkce,dizi,diziler,yerli,turk dizileri,turkish dubbed",
 "Azerbaijan": "azerbaijan,azeri,azerbaijani",
 "Armenia": "armenia,armenian,hayeren",
 "Georgia": "georgian,sakartvelo",
 "Kazakhstan": "kazakhstan,kazakh",
 "Uzbekistan": "uzbekistan,uzbek",
 "Russia": "russia,russian,rossiya,russkiy,russkie,ru filmy",
 "Ukraine": "ukraine,ukrainian,ukraina,ukrainska",
 "Belarus": "belarus,belarusian",
 "Poland": "poland,polish,polska,polski,polskie,lektor,lektor pl",
 "Czechia": "czech,czechia,czech republic,cesky,ceske,cesko",
 "Slovakia": "slovakia,slovak,slovensky,slovenske",
 "Hungary": "hungary,hungarian,magyar",
 "Romania": "romania,romanian,romana,romanesc,moldova,moldovan",
 "Bulgaria": "bulgaria,bulgarian,balgarski",
 "Serbia": "serbia,serbian,srpski,srbija",
 "Croatia": "croatia,croatian,hrvatski,hrvatska",
 "Bosnia": "bosnia,bosnian,bosanski,bih,bosnia and herzegovina",
 "Montenegro": "montenegro,montenegrin,crnogorski",
 "Macedonia": "macedonia,macedonian,north macedonia,makedonski",
 "Slovenia": "slovenia,slovenian,slovene,slovenski",
 "Albania": "albania,albanian,shqip,shqiperi,shqiptar",
 "Kosovo": "kosovo,kosovar",
 "Balkan": "balkan,balkans,ex yu,exyu,yugoslavia,yugoslav",
 "Greece": "greece,greek,hellas,ellinika,elliniki",
 "Cyprus": "cyprus,cypriot",
 "Germany": "germany,german,deutsch,deutsche,deutschland,de filme,austrian,austria,osterreich,swiss german",
 "Switzerland": "switzerland,swiss,schweiz,suisse,svizzera",
 "France": "france,french,francais,francaise,vf,vostfr,films francais",
 "Belgium": "belgium,belgian,belgique,belgie,flemish,vlaams",
 "Netherlands": "netherlands,netherland,dutch,nederlands,nederland,holland,nl films",
 "Italy": "italy,italian,italiano,italiana,italia,film italiani",
 "Spain": "spain,spanish,espana,espanol,espanola,castellano,castilian,catalan,catala,euskera,basque,galician,galego",
 "Latino": "latino,latina,latin american,latinoamerica,latam,hispanic,spanish latino,espanol latino,doblaje latino",
 "Mexico": "mexico,mexican,mexicano,mexicana",
 "Argentina": "argentina,argentine,argentino,argentinian",
 "Brazil": "brazil,brazilian,brasil,brasileiro,brasileira,nacional brasil,dublado,dublados,dublada,dubladas",
 "Portugal": "portugal,portuguese,portugues,portuguesa,pt pt",
 "Colombia": "colombia,colombian,colombiano",
 "Chile": "chile,chilean,chileno",
 "Peru": "peru,peruvian,peruano",
 "Venezuela": "venezuela,venezuelan,venezolano",
 "Ecuador": "ecuador,ecuadorian",
 "Bolivia": "bolivia,bolivian",
 "Uruguay": "uruguay,uruguayan",
 "Paraguay": "paraguay,paraguayan",
 "Cuba": "cuba,cuban,cubano",
 "Dominican Republic": "dominican,dominicana,republica dominicana",
 "Puerto Rico": "puerto rico,puerto rican,boricua",
 "Central America": "central america,centroamerica,guatemala,guatemalan,honduras,honduran,el salvador,salvadoran,nicaragua,nicaraguan,costa rica,costa rican,panama,panamanian",
 "Caribbean": "caribbean,caribe,west indies,trinidad,trinidadian,jamaica,jamaican,barbados,bajan,bahamas",
 "Haiti": "haiti,haitian,kreyol,creole haitien",
 "Nordic": "nordic,scandinavian,scandinavia,norden",
 "Sweden": "sweden,swedish,svenska,svensk,sverige",
 "Norway": "norway,norwegian,norsk,norge",
 "Denmark": "denmark,danish,dansk,danmark",
 "Finland": "finland,finnish,suomi,suomalainen",
 "Iceland": "iceland,icelandic,islenska",
 "Baltic": "baltic,baltics,lithuania,lithuanian,lietuviu,latvia,latvian,latviesu,estonia,estonian,eesti",
 "China": "china,chinese,mandarin,zhongwen,putonghua,c drama,cdrama,chinese drama",
 "Hong Kong": "hong kong,cantonese,hk movies",
 "Taiwan": "taiwan,taiwanese",
 "Japan": "japan,japanese,nihon,nippon,j drama,jdrama,japanese drama",
 "Korea": "korea,korean,south korea,hanguk,k drama,kdrama,korean drama",
 "Thailand": "thailand,thai,lakorn",
 "Vietnam": "vietnam,vietnamese,viet",
 "Philippines": "philippines,filipino,pilipino,tagalog,pinoy,pinay,cebuano",
 "Indonesia": "indonesia,indonesian,bahasa indonesia,sinetron",
 "Malaysia": "malaysia,malaysian,malay,melayu",
 "Singapore": "singapore,singaporean",
 "Cambodia": "cambodia,khmer,cambodian",
 "Myanmar": "myanmar,burmese,burma",
 "Laos": "laos,lao,laotian",
 "Mongolia": "mongolia,mongolian",
 "Africa": "africa,african,afro,pan african",
 "Nigeria": "nigeria,nigerian,nollywood,yoruba,igbo,hausa,naija",
 "Ghana": "ghana,ghanaian,ghallywood,twi",
 "Kenya": "kenya,kenyan,swahili,kiswahili",
 "Tanzania": "tanzania,tanzanian,bongo",
 "Ethiopia": "ethiopia,ethiopian,amharic,habesha,eritrea,eritrean,tigrinya",
 "Somalia": "somalia,somali,soomaali",
 "South Africa": "south africa,south african,afrikaans,zulu,xhosa,mzansi",
 "Uganda": "uganda,ugandan",
 "Senegal": "senegal,senegalese,wolof",
 "Cameroon": "cameroon,cameroonian",
 "Ivory Coast": "ivory coast,cote d ivoire,ivoirian",
}

# Genres: words and phrases in many languages (English, Spanish, Portuguese, French, Italian, German, Dutch, Turkish,
# Arabic in Latin letters, Polish, Russian in Latin letters, Hindi in Latin letters).
GENRES = """
news,noticias,nachrichten,actualites,
action,action adventure,actions,accion,acao,azione,aksiyon,akcja,boevik,boeviki,aksi,
adventure,adventures,aventura,aventuras,aventure,avventura,abenteuer,macera,przygodowy,
animation,animated,animations,animacion,animacao,animazione,animiert,animasyon,animacja,cartoon,cartoons,dibujos,
dibujos animados,desenhos,desenho,dessin anime,dessins animes,cartoni,cartoni animati,zeichentrick,cizgi film,
anime,manga,donghua,
comedy,comedies,comedia,comedias,comedie,commedia,komodie,komedi,komedia,komediya,hasya,romcom,rom com,romantic comedy,
sitcom,sitcoms,stand up,standup,stand up comedy,
crime,crimes,crimen,crime drama,policial,policier,polar,poliziesco,krimi,suc,kryminal,true crime,gangster,mafia,heist,
documentary,documentaries,documental,documentales,documentario,documentarios,documentaire,documentaires,documentario,
dokumentation,doku,dokumentar,belgesel,dokument,dokumentalny,docs,docu,docuseries,nature,wildlife,history channel,
drama,dramas,dramatic,drame,dramma,dramat,dram,melodrama,
family,families,familia,familiar,famille,familiare,familie,aile,rodzinny,
fantasy,fantasia,fantastique,fantastico,fantastik,fantasy movies,
history,historical,historia,historico,histoire,historique,storico,historisch,tarih,period drama,costume drama,
horror,horrors,terror,terreur,orreur,horreur,orrore,gruselfilm,korku,horror movies,slasher,zombie,zombies,scary,
kids,kid,children,childrens,child,infantil,infantiles,enfants,enfant,bambini,kinder,cocuk,dzieci,junior,toddlers,preschool,
teen,teens,teenager,young adult,juvenil,
music,musical,musicals,musica,musique,musik,muzik,concert,concerts,
mystery,mysteries,misterio,mystere,mistero,gizem,whodunit,detective,
romance,romantic,romantica,romantico,romantique,romantico,romantik,romantyczny,love stories,love story,
sci fi,scifi,science fiction,ciencia ficcion,ficcao cientifica,science fiction,fantascienza,bilim kurgu,fantastyka,space,
thriller,thrillers,suspense,suspenso,suspens,gerilim,dreszczowiec,psychological thriller,erotic thriller,
war,wars,war movies,guerra,guerre,krieg,savas,wojenny,military,
western,westerns,oeste,cowboy,cowboys,
biography,biographies,biographical,biopic,biopics,biografia,biographie,biyografi,
superhero,superheroes,super heroes,super heroe,comics,comic,comic book,
martial arts,kung fu,kungfu,karate,wuxia,samurai,ninja,
christmas,xmas,holiday,holidays,navidad,natal,noel,weihnachten,halloween,easter,thanksgiving,
classic,classics,clasicos,classiques,classici,klassiker,oldies,golden age,retro,vintage,black and white,
cult,cult classics,b movies,grindhouse,
reality,reality tv,reality show,game show,game shows,talk show,talk shows,
soap,soaps,soap opera,telenovela,telenovelas,novela,novelas,
spy,espionage,espionaje,agent,
disaster,survival,
noir,film noir,neo noir,
erotic,erotica,
short,shorts,short films,cortometrajes,
indie,independent,arthouse,art house,festival,cannes,
award,awards,oscar,oscars,academy award,academy awards,golden globe,emmy,bafta,
lgbt,lgbtq,queer,gay,
faith,religious,christian,biblical,islamic,
cooking,food,travel,lifestyle,home and garden,
mini series,miniseries,limited series,anthology,
""".replace("\n", "")

# Sports, leagues, wrestling and fight brands, motor sport, events (Sports folder).
SPORTS = """
sport,sports,deportes,deporte,esportes,esporte,spor,sporty,sportif,sportivi,
wwe,wwe raw,smackdown,nxt,wrestlemania,royal rumble,summerslam,survivor series,wwe main event,main event,aew,aew dynamite,aew rampage,
aew collision,impact wrestling,tna,njpw,new japan,roh,ring of honor,nwa,lucha,lucha libre,aaa,cmll,wrestling,lucha libre aaa,
ufc,ufc fight night,fight night,fight nights,bellator,pfl,one championship,one fc,ksw,cage warriors,invicta,mma,
boxing,boxeo,boxe,boks,dazn boxing,top rank,matchroom,golden boy,pbc,premier boxing,kickboxing,glory kickboxing,muay thai,
bare knuckle,bkfc,power slap,
nba,wnba,nfl,nhl,mlb,mls,ncaa,ncaaf,ncaab,cfl,xfl,ufl,ahl,ohl,whl,chl,nll,pll,
premier league,epl,la liga,laliga,serie a,bundesliga,ligue 1,eredivisie,liga mx,champions league,europa league,
conference league,uefa,fifa,world cup,euro 2024,copa america,copa libertadores,concacaf,afcon,
football,futbol,futebol,soccer,calcio,fussball,voetbal,pilka nozna,
basketball,baloncesto,basquete,basket,
baseball,beisbol,hockey,ice hockey,
golf,pga,lpga,liv golf,the masters,ryder cup,
tennis,tenis,atp,wta,wimbledon,us open,roland garros,australian open,
cricket,ipl,bbl,psl,cpl,t20,test cricket,the hundred,
rugby,six nations,super rugby,nrl,afl,aussie rules,
f1,formula 1,formula one,motogp,nascar,indycar,wrc,rally,motorsport,motorsports,motor sport,supercross,motocross,
dakar,le mans,
cycling,tour de france,giro,vuelta,
athletics,olympics,olympic,paralympics,
darts,snooker,billiards,
horse racing,racing,greyhound,
esports,e sports,gaming,
ppv,pay per view,sports documentary,30 for 30,
""".replace("\n", "")

SERVICES = """
netflix,netflix originals,disney,disney+,disney plus,hbo,hbo max,max originals,amazon,amazon prime,prime video,
apple tv,apple tv+,apple tv plus,hulu,paramount,paramount+,paramount plus,peacock,starz,showtime,crave,britbox,acorn,
acorn tv,shudder,crunchyroll,funimation,mubi,discovery,discovery+,discovery plus,mgm,mgm+,amc,amc+,fx,national geographic,
nat geo,youtube,youtube originals,youtube premium,tubi,pluto,pluto tv,freevee,roku,roku channel,osn,osn+,shahid,shahid vip,
zee5,hotstar,jiocinema,jio cinema,sonyliv,sony liv,voot,mx player,alt balaji,ullu,aha video,sun nxt,eros now,hoichoi,
viaplay,canal+,canal plus,movistar,movistar+,globoplay,skyshowtime,sky cinema,sky originals,now tv,stan,videoland,ziggo,rtl+,
joyn,magenta tv,waipu,blutv,exxen,tabii,starzplay,iqiyi,wetv,viu,vidio,iwant,kocowa,rakuten,rakuten viki,viki,
curiosity stream,curiositystream,hallmark,lifetime,bet+,allblk,crackle,plex,kanopy,criterion,criterion channel,
""".replace("\n", "")

QUALITY = "4k,uhd,ultra hd,2160p,hdr,hdr10,dolby vision,3d,imax,atmos,remux"

# Words too general to name a folder of their own (first-word folders).
GENERIC = "the,a,an,new,best,top,all,movies,movie,films,film,series,tv,shows,show,vod,hd,fhd,uhd,sd,my,our,most,latest,classic,old,peliculas,pelicula,filmes,filmy,dizi,serie,series tv,top rated,popular,trending,collection,collections"

def split(s):
    return [norm(x) for x in s.split(",") if norm(x)]

places = {}
for folder, words in PLACES.items():
    for w in split(words):
        places.setdefault(w, folder)

data = {
    "version": 1,
    "places": dict(sorted(places.items())),
    "genres": sorted(set(split(GENRES))),
    "sports": sorted(set(split(SPORTS))),
    "services": sorted(set(split(SERVICES))),
    "quality": sorted(set(split(QUALITY))),
    "generic": sorted(set(split(GENERIC))),
}
# A word can only mean one thing: places win over genres; sports over genres.
data["genres"] = [g for g in data["genres"] if g not in places and g not in data["sports"]]
out = os.path.join(os.path.dirname(__file__), "app/src/main/assets/sorting.json")
with open(out, "w") as f:
    json.dump(data, f, ensure_ascii=False, separators=(",", ":"))
print(out, os.path.getsize(out), "bytes,", len(places), "places,", len(data["genres"]), "genres,", len(data["sports"]), "sports,", len(data["services"]), "services")
