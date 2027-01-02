const fs=require("fs");
const ty='Inter',cd='Barlow Condensed',mn='DejaVu Sans Mono';
const white='#f6f8f8',silver='#acb5bb',lime='#c4ff42',aqua='#6ddbd2',edge='#2e3438',ink='#101315',base='#080a0c',red='#ff644f';
const rect=(x,y,w,h,f,r=0,b='none',a=1)=>`<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${r}" fill="${f}" opacity="${a}" stroke="${b}"/>`;
const line=(x,y,xx,yy,c=edge,w=1)=>`<path d="M${x} ${y} L${xx} ${yy}" stroke="${c}" stroke-width="${w}" fill="none"/>`;
const txt=(x,y,t,s=15,c=white,b=400,f=ty,ls=0,it=false,an='start')=>`<text x="${x}" y="${y}" font-family="${f}" font-size="${s}" font-weight="${b}" fill="${c}" letter-spacing="${ls}" font-style="${it?'italic':'normal'}" text-anchor="${an}">${t}</text>`;
const mono=(x,y,t,c=silver,s=12,l=1.1)=>txt(x,y,t,s,c,400,mn,l);
const head=(x,y,t,s=30,c=white)=>txt(x,y,t,s,c,700,cd,.2,true);
const rep=(n,f)=>Array.from({length:n},(_,i)=>f(i)).join('');
const defs=`<defs>
<linearGradient id="tyre" x2="0" y2="1"><stop stop-color="#202427"/><stop offset=".15" stop-color="#101213"/><stop offset=".53" stop-color="#2a2d30"/><stop offset=".88" stop-color="#101214"/><stop offset="1" stop-color="#282b2b"/></linearGradient>
<linearGradient id="body" x2="0" y2="1"><stop stop-color="#41474b"/><stop offset=".35" stop-color="#141719"/><stop offset=".62" stop-color="#060708"/><stop offset="1" stop-color="#202425"/></linearGradient>
<linearGradient id="paint"><stop stop-color="#95db28"/><stop offset=".45" stop-color="#dcff63"/><stop offset=".9" stop-color="#81bd12"/><stop offset="1" stop-color="#5c8610"/></linearGradient>
<linearGradient id="fade"><stop stop-color="#151a17" stop-opacity="0"/><stop offset="1" stop-color="#647a28" stop-opacity=".38"/></linearGradient>
<pattern id="dot" width="9" height="9" patternUnits="userSpaceOnUse"><circle cx="1" cy="1" r=".8" fill="#a6b48d" opacity=".35"/></pattern>
<pattern id="stripe" width="9" height="9" patternUnits="userSpaceOnUse" patternTransform="skewX(-28)"><rect width="2" height="9" fill="#9ab673" opacity=".32"/></pattern>
</defs>`;
function car(){
const side=`<g stroke-linejoin="round">
<path fill="#090a0b" stroke="#404546" d="M31 0V-16L89 -47L161 -50L205 -64L379 -65L433 -42L445 0Z"/>
<path d="M33 -5L82 -49L198 -62L212 -45L288 -41L341 -32L399 -54L436 -12" fill="none" stroke="#777f70"/>
<path d="M100 -51L179 -60L198 -53L186 -41L119 -33L155 -48Z" fill="#71a620"/>
<path d="M88 -52L197 -62" stroke="#d7ffad" stroke-width="1.5"/>
<path fill="url(#body)" stroke="#42494b" d="M43 0L82 -11Q144 -22 170 -39L209 -54L280 -55Q308 -50 315 -27L328 -17L469 -5L474 0Z"/>
<path d="M78 -10Q130 -22 179 -43L225 -57L295 -54Q317 -49 313 -33L291 -26Q248 -33 209 -34L175 -32L129 -16Z" fill="url(#paint)"/>
<path d="M156 -34L223 -52L258 -53L242 -44L219 -41Z" fill="#121712"/>
<path d="M297 -51L285 -34L305 -28Q316 -48 297 -51Z" fill="#0b0c0d" stroke="#62734b"/>
<path d="M230 -30L278 -25L256 -20L210 -22Z" fill="#060705"/>
${rep(11,i=>line(164+i*4,-21-i*.55,172+i*4,-16-i*.5,'#626a58',1))}
<path d="M330 -14L486 -4L486 0L333 -5Z" fill="url(#paint)"/>
<path d="M302 -22L317 -37L330 -37L326 -34L316 -34Z" fill="#7c922a"/>
<path d="M316 -42H330Q334 -42 333 -38L330 -35H316Z" fill="#bef743"/>
<path fill="#101312" stroke="#585e60" d="M410 -5L369 -55L380 -55L414 -11L422 -10L421 -49L427 -49L430 -10L443 -6L414 -55L421 -55L452 -6Z"/>
<path d="M45 -11L93 -55L97 -50L61 -9L107 -11L106 -54H110L117 -9Z" stroke="#494f4f" fill="#121417"/>
<path d="M451 0L459 -60L465 -83L500 -82L504 -71L491 0Z" stroke="#747c7a" fill="url(#body)"/>
${rep(4,i=>`<path d="M${459+8*i} 0L${466+8*i} -54L${477+6*i} -80" stroke="${i===3?lime:'#5b6557'}" fill="none" stroke-width="${i===3?2:1}"/>`)}
<path d="M460 -82L503 -83L505 -79L466 -78Z" fill="${lime}"/>
<path d="M19 0L18 -51L21 -58L56 -60L65 -23V0Z" fill="#141615" stroke="#545a58"/>
${rep(4,i=>line(24+8*i,0,24+8*i,-54,i===0?lime:'#62675e',1.5))}
<path d="M17 -58L62 -60L66 -53L17 -54Z" fill="#bcfc38"/>
${[60,362].map((x,i)=>`<g transform="translate(${x} -89)">${rect(0,0,70,i?38:45,'url(#tyre)',7,'#4a4e50')}${rep(9,z=>line(4+z*7.7,4,6+z*7.7,i?34:40,'#282c2b',.6))}${line(6,2,64,2,lime,1.6)}${line(8,5,61,5,'#606658')}${line(4,i?35:42,65,i?35:42,'#606658')}</g>`).join('')}
</g>`;
return `<g transform="translate(1164 174) scale(-.95 .95)">${side}<g transform="scale(1 -1)">${side}</g>
<path d="M100 0L208 -16L249 -18L257 0L249 18L208 16Z" fill="url(#body)" stroke="#525654"/>
<path d="M109 0L218 -6L245 0L218 6Z" fill="url(#paint)"/>
<ellipse cx="280" cy="0" rx="31" ry="17" fill="#020303" stroke="#555959" stroke-width="2"/>
<circle cx="275" cy="0" r="11" fill="#e5e8cb"/><path d="M267 -5L276 -10L284 -5V5L276 10L267 5Z" fill="#fe6727"/>
<path d="M260 -17Q319 -18 320 0Q319 18 260 17M318 0H346" stroke="#080c0a" stroke-width="5" fill="none"/>
<path d="M260 -18Q319 -19 320 0Q319 19 260 18M318 0H346" stroke="#63695e" stroke-width="1" fill="none"/>
<path d="M326 0L401 -3L488 -2V2L401 3Z" fill="#12160e"/>
<g transform="translate(370 0) scale(-1 1) rotate(-90)">${txt(0,5,'27',16,white,700,cd,0,true,'middle')}</g></g>`;
}
function bg(i){
return rect(0,0,1200,900,base)+rect(0,0,1200,61,'#0e1113')+line(0,61,1200,61)+
rep(3,j=>`<path d="M${35+11*j} 40l10 -20h8l-10 20Z" fill="${lime}"/>`)+
head(88,40,'F1 RACE STRATEGY',28)+line(289,20,289,42,'#41474b')+mono(308,35,'2025  /  TELEMETRY',silver,13)+
mono(595,35,'01   SILVERSTONE',i===1?lime:silver,13,.65)+mono(774,35,'02   RACE EXPLORER',i===2?lime:silver,13,.65)+mono(970,35,'03   TELEMETRY',i===3?lime:silver,13,.65)+
rect([0,591,770,966][i],58,[0,143,162,128][i],3,lime)+rep(4,x=>rep(4,y=>(x+y)%2?'':rect(1141+x*6,19+y*6,6,6,'#c7ced0')))+
line(35,850,1165,850)+mono(35,878,'OPENF1   /   BIGQUERY   /   dbt   /   BQML',silver,11)+txt(1165,878,'ARPAN PIPLAI     /     0'+i+'   OF   03',11,silver,400,mn,1,false,'end')
}
function box(x,y,w,h,t,desc){return rect(x,y,w,h,ink,14,edge)+rect(x+22,y+22,4,21,lime)+head(x+36,y+42,t,29)+txt(x+23,y+69,desc,14,silver)}
function silverstone(){
let svg=bg(1)+rect(606,62,594,228,'url(#fade)')+rect(663,62,537,228,'url(#dot)')+
`<path d="M740 290L881 62H970L829 290Z M845 290L986 62H1115L974 290Z" fill="#b2f929" opacity=".11"/><path d="M991 290L1132 62H1170L1029 290Z" fill="url(#stripe)"/>`+
line(738,172,1200,172,'#505948')+car()+
mono(36,102,'BRITISH GRAND PRIX    /    SILVERSTONE    /    HOLDOUT RACE',lime,13,.9)+
head(32,187,'P19 TO THE',88)+head(384,187,'PODIUM',88,lime)+
txt(36,226,'Nico Hülkenberg gained 16 places. When did the model see it coming?',17,white,400)+
mono(36,266,'27   HÜLKENBERG      /      2 STOPS      /      LAPS  09 + 42',silver,13,.55)+
box(34,303,660,333,'THE FIGHT FOR THIRD','Predicted podium probability (%) at five-lap checkpoints')+
box(710,303,456,333,'PODIUM PICKS','Correct picks out of three at each checkpoint')+
rect(34,653,1132,177,ink,14,edge)+head(58,695,'DID THE MODEL WIN?',30)+
txt(58,729,'Hülkenberg ran third at laps 35 and 40.',15,white)+txt(58,753,'The model still picked Verstappen. It only',15,white)+txt(58,777,'put Hülkenberg in its top three at lap 45.',15,white)+
line(465,675,465,805)+mono(492,690,'PRECISION @ 3',silver,12)+mono(765,690,'MODEL',silver,12)+mono(898,690,'BASELINE',silver,12)+mono(1055,690,'DELTA',silver,12)+
line(490,702,1135,702)+line(490,752,1135,752)+txt(492,735,'Validation  ·  4 races',16)+txt(492,786,'Silverstone  ·  1 race',16)+
head(765,737,'83.3%',29)+head(765,788,'73.3%',29)+head(899,737,'79.2%',29)+head(899,788,'80.0%',29)+
head(1055,737,'+4.1 pp',25,lime)+head(1055,788,'−6.7 pp',25,'#ff9184')+txt(58,812,'Baseline picks the current top three. Precision@3 is the share of picks that made the final podium.',12,silver);
return svg;
}
function explorer(){
return bg(2)+mono(36,105,'SEASON 2025    /    24 RACES',lime,13)+head(32,184,'RACE EXPLORER',83)+
txt(36,221,'Pick a Grand Prix to compare the drivers and their pit crews.',17)+
rect(756,91,409,137,ink,12,edge)+mono(778,120,'GRAND PRIX',lime,12)+
box(34,255,674,460,'DRIVER STRATEGY','Grid to finish  /  Gain in places  /  Stops  /  Median clean lap in seconds')+
box(724,255,442,460,'PIT CREWS','Median stationary time per stop (s)  ·  Lower is faster')+
rect(34,733,1132,97,ink,12,edge)+mono(57,766,'TIMING COVERAGE',lime,13)+
txt(57,791,'Australia and Canada lack reliable crew timing. Miami lacks reliable lap data.',14,white)+
txt(57,812,'Clean laps can include safety car and virtual safety car periods. A blank denotes unavailable timing.',14,silver);
}
function telemetry(){
return bg(3)+mono(36,101,'BRITISH GRAND PRIX    /    SILVERSTONE    /    2025',lime,13)+head(33,166,'LAP TELEMETRY',76)+
txt(36,201,'Pick a driver to follow the race from the first recorded lap to the last.',16)+
rect(756,83,409,130,ink,12,edge)+mono(778,113,'DRIVER',lime,12)+
box(34,235,1132,238,'GAP TO THE LEADER','Seconds behind the first driver to complete the same lap. A smaller gap is closer.')+
box(34,490,1132,345,'TIMING SHEET','Lap and sector times in seconds   /   Trap in km/h   /   Track in °C   /   Podium probability (%) every fifth lap')+
txt(56,818,'IN and OUT mark pit laps. Weather uses the latest reading within five minutes of the lap end. A dash means unavailable.',13,silver);
}
for(let i=1;i<=3;i++){
fs.writeFileSync('sheet'+i+'.svg',`<svg xmlns="http://www.w3.org/2000/svg" width="1200" height="900" viewBox="0 0 1200 900">${defs}${i===1?silverstone():i===2?explorer():telemetry()}</svg>`);
}
