#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-ceramics-lib-12-crystalline-zinc-silicate-glaze-fans
// Study 12: Crystalline Zinc Silicate Glaze Fans (Willemite Macro-Crystalline Porcelain)
// Slender wheel-thrown porcelain bud vase standing in an unglazed alumina-washed
// kiln catch saucer with a glassy pooled glaze runoff moat. Radiating acicular
// zinc-silicate (willemite, Zn2SiO4) crystal rosettes and twin-fan sheaves grow
// across the cobalt-teal vitreous glaze matrix, exhibiting impinging growth
// boundaries, concentric kiln-hold thermal rings, 2-depth subsurface crystal
// parallax, and true radial anisotropic chatoyant shimmer perpendicular to the
// crystal needles.
// uOpen (0..1) advances thermal-hold crystal growth radius and halo ring width.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265;
const float TAU = 6.28318530;
const float FAR = 18.0;

float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }
vec3 sat(vec3 x) { return clamp(x, 0.0, 1.0); }

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, s, -s, c);
}

vec3 safeNorm(vec3 v) {
    float l = length(v);
    return l > 1e-6 ? v / l : vec3(0.0, 1.0, 0.0);
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-5);
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// Hash without sine (David Hoskins)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float s = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        s += a * vnoise2(p);
        p = m * p * 2.02 + vec2(13.1, 7.9);
        a *= 0.5;
    }
    return s;
}


float yaw(){return .51*sin(TAU*(fract(uTime/3.)-.4));}
float profile(float y){
 y=clamp(y,.066,1.49); float t;
 t=(y-0.0660000)/0.0740000; if(y<=0.1400000)return 0.2010000+t*(0.0000000+t*(0.0062400+t*0.0017600));
 t=(y-0.1400000)/0.1600000; if(y<=0.3000000)return 0.2090000+t*(0.0384000+t*(0.0594000+t*-0.0188000));
 t=(y-0.3000000)/0.3400000; if(y<=0.6400000)return 0.2880000+t*(0.2142000+t*(0.0685000+t*-0.0757000));
 t=(y-0.6400000)/0.1950000; if(y<=0.8350000)return 0.4950000+t*(0.0711750+t*(-0.0253500+t*-0.0068250));
 t=(y-0.8350000)/0.2450000; if(y<=1.0800000)return 0.5340000+t*(0.0000000+t*(-0.0773000+t*-0.0187000));
 t=(y-1.0800000)/0.2400000; if(y<=1.3200000)return 0.4380000+t*(-0.2064000+t*(-0.3354000+t*0.2588000));
 t=(y-1.3200000)/0.1000000; if(y<=1.4200000)return 0.1550000+t*(-0.0420000+t*(0.0370000+t*-0.0080000));
 t=(y-1.4200000)/0.0700000; if(y<=1.4900000)return 0.1420000+t*(0.0056000+t*(0.0203000+t*-0.0119000));
return .156;}
float meridian(float y){
 if(y<0.1210000)return 0.0000000+(y-0.0660000)*1.0039931;
 if(y<0.1760000)return 0.0552196+(y-0.1210000)*1.0397682;
 if(y<0.2310000)return 0.1124069+(y-0.1760000)*1.1081562;
 if(y<0.2860000)return 0.1733555+(y-0.2310000)*1.1628049;
 if(y<0.3410000)return 0.2373097+(y-0.2860000)*1.1900555;
 if(y<0.3960000)return 0.3027628+(y-0.3410000)*1.2107796;
 if(y<0.4510000)return 0.3693557+(y-0.3960000)*1.2131261;
 if(y<0.5060000)return 0.4360776+(y-0.4510000)*1.1960164;
 if(y<0.5610000)return 0.5018585+(y-0.5060000)*1.1613829;
 if(y<0.6160000)return 0.5657346+(y-0.5610000)*1.1138145;
 if(y<0.6710000)return 0.6269944+(y-0.6160000)*1.0655119;
 if(y<0.7260000)return 0.6855975+(y-0.6710000)*1.0379262;
 if(y<0.7810000)return 0.7426835+(y-0.7260000)*1.0160755;
 if(y<0.8360000)return 0.7985676+(y-0.7810000)*1.0025153;
 if(y<0.8910000)return 0.8537060+(y-0.8360000)*1.0039694;
 if(y<0.9460000)return 0.9089243+(y-0.8910000)*1.0302039;
 if(y<1.0010000)return 0.9655855+(y-0.9460000)*1.0901563;
 if(y<1.0560000)return 1.0255441+(y-1.0010000)*1.1896697;
 if(y<1.1110000)return 1.0909759+(y-1.0560000)*1.3678238;
 if(y<1.1660000)return 1.1662062+(y-1.1110000)*1.6686653;
 if(y<1.2210000)return 1.2579828+(y-1.1660000)*1.7566109;
 if(y<1.2760000)return 1.3545964+(y-1.2210000)*1.5742715;
 if(y<1.3310000)return 1.4411813+(y-1.2760000)*1.2058782;
 if(y<1.3860000)return 1.5075046+(y-1.3310000)*1.0191986;
 if(y<1.4410000)return 1.5635606+(y-1.3860000)*1.0051883;
 if(y<1.4900000)return 1.6188459+(y-1.4410000)*1.0243585;
return 1.6690395;}

vec2 mapScene(vec3 p){
 float r=length(p.xz),y=p.y;
 float wall=r-profile(y);
 float bottle=smax(wall,max(.066-y,y-1.49),.022);
 bottle=smax(bottle,-smax(wall+.035,.148-y,.035),.021);
 float dish=smax(r-.536-.67*y,max(-y,y-.146),.024);
 dish=smax(dish,-smax(r-.454-.93*y,.066-y,.054),.019);
 float meniscus=.098+.023*exp(-max(0.,r-.21)*41.)+.014*exp(-max(0.,.544-r)*60.);
 float pool=max(y-meniscus,max(.066-y,r-.56));
 float body=smin(bottle,pool,.022);
 if(dish<body)return vec2(dish,2.);
 return vec2(body,y<.128&&r>.219?3.:1.);
}

float mapDist(vec3 p) {
    return mapScene(p).x;
}

vec3 calcNormal(vec3 p) {
    const vec2 k = vec2(1.0, -1.0);
    const float e = 0.00075;
    return safeNorm(
        k.xyy * mapDist(p + k.xyy * e) +
        k.yyx * mapDist(p + k.yyx * e) +
        k.yxy * mapDist(p + k.yxy * e) +
        k.xxx * mapDist(p + k.xxx * e)
    );
}

vec2 traceScene(vec3 ro, vec3 rd, float tMax) {
    float t = max(.04,ro.z-.65);
    float tPrev = t;
    const float hitEps = 0.00014;
    for (int i = 0; i < 170; i++) {
        if (t > tMax) break;
        vec2 h = mapScene(ro + rd * t);
        if (h.x < hitEps) {
            if (h.x < 0.0) {
                float a = tPrev, b = t;
                for (int j = 0; j < 5; j++) {
                    float m = 0.5 * (a + b);
                    if (mapDist(ro + rd * m) < 0.0) b = m;
                    else a = m;
                }
                t = 0.5 * (a + b);
                h = mapScene(ro + rd * t);
            }
            return vec2(t, h.y);
        }
        tPrev = t;
        t += clamp(h.x * 0.49, 0.00006, 0.22);
    }
    return vec2(-1.0, 0.0);
}

float calcShadow(vec3 ro, vec3 rd) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 42; i++) {
        float h = mapDist(ro + rd * t);
        if (h < 0.0004) return 0.0;
        res = min(res, 4.0 * h / t);
        t += max(h * 0.51, 0.009);
        if (t > 6.5) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.020 * float(i);
        float d = min(mapDist(p + n * h), p.y + n.y * h);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return clamp(1.0 - 2.2 * occ, 0.15, 1.0);
}

// ---------------------------------------------------------------------------

vec3 light(){
 if(uLightMode==2)return normalize(vec3(1.,.28,.13));
 if(uLightMode==3)return normalize(vec3(-.45,.76,-1.));
 return normalize(vec3(-.83,.91,.72));
}
vec3 shadeBench(vec3 p,vec3 l,vec3 rd,int mode){
 float r=length(p.xz);
 float occlusion=.12+.88*smoothstep(.53,.89,r);
 float cone=exp(-.28*sq(p.x+.89)-.19*sq(p.z+.17));
 float grain=fbm2(p.xz*8.)+.45*vnoise2(p.xz*197.);
 float vis=r>4.?1.:calcShadow(p,l);grain=mix(grain,.7,smoothstep(2.,5.,r));
 return vec3(.076,.072,.066)*(.76+.34*grain)*(.23+cone*1.46)*occlusion*(.25+.75*vis)+vec3(.005,.006,.008);
}
// Random widths and reflectances within a hierarchy of radial sheaves.
float melt(vec3 q){
 float k=floor(q.y);
 return mix(vnoise2(q.xz+17.*k),vnoise2(q.xz+17.*(k+1.)),smoothstep(0.,1.,fract(q.y)));
}
float stalk(vec2 d,float f,float seed){
 return vnoise2(d*f+seed);
}
struct Fan{float age;float nextAge;vec2 ray;float tone;float fiber;float fracture;};
Fan growth(vec2 uv,float radius,float layer,float px){
 Fan fan=Fan(3.,3.,vec2(.001),.5,.5,0.);
 float count=layer<.5?10.:23.;
 vec2 grid=vec2(count/TAU,count/3.17);
 vec2 q=uv*grid;
 for(int y=-1;y<=1;y++)for(int x=-2;x<=2;x++){
    vec2 id=floor(q)+vec2(x,y);
    vec2 key=vec2(mod(id.x,count),id.y)+vec2(14.2,3.1)+layer*27.;
    vec2 site=(id+.08+.84*hash22(key))/grid;
    float seed=hash12(key+47.);
    if(seed<.22)continue;
    vec2 v=uv-site;
    v.x*=max(.29,radius);
    float len=length(v);
    float size=(.048+.179*hash12(key+31.))*(10./count);
    if(len>size*1.38)continue;
    vec2 d=v/max(len,.00001);
    float opening=hash12(key+12.);
    float twin=abs(dot(d,rot2(seed*TAU)[0]));
    float env=mix(1.,.19+.81*smoothstep(.23,.64,twin),smoothstep(.37,.74,opening));
    float branch=stalk(d,8.,seed*119.);
    float tuft=stalk(d,29.,seed*34.);
    float fiber=mix(stalk(d,93.,seed*61.),.5,smoothstep(.45,1.65,px*93./max(len,.001)));
    float reach=(.86+.19*branch+.077*tuft+.038*fiber)*env;
    float age=len/(size*reach);
    if(age<fan.age){
      fan.nextAge=fan.age;fan.age=age;fan.ray=d;fan.tone=seed;
      fan.fiber=.35*branch+.35*tuft+.30*fiber;
      fan.fracture=reach;
    }else fan.nextAge=min(fan.nextAge,age);
 }
 return fan;
}
vec3 mineral(Fan f,vec3 base,vec2 h,float energy,float layer,float cloud){
 float limit=1.+.21*sat(uOpen);
 float a=f.age;
 float coverage=1.-smoothstep(limit-.015,limit+.015,a);
 float band=a*mix(1.,f.fracture,.58)+.035*(cloud-.5);
 float edge=exp(-sq((a-limit+.047)/(.034+.017*sat(uOpen))));
 float front=.43+.24*f.tone;
 float variation=.55+.45*cos(31.*f.tone);
 float terrace=exp(-sq((band-front-.099)/.012))+.72*exp(-sq((band-front+.081)/.016));
 float zone=exp(-sq((band-front)/.08))+.52*exp(-sq((band-.27)/.038));
 float seam=smoothstep(0.,.055,f.nextAge-a);
 float silk=exp(-sq((dot(h,f.ray)+.14*(f.fiber-.5))/.084));
 vec3 hue=mix(vec3(.008,.082,.144),vec3(.36,.53,.41),f.tone);
 hue=mix(hue,vec3(.62,.402,.164),.73*zone*(.24+.76*variation));
 vec3 coat=hue*(.26+1.14*f.fiber)*(.43+.67*cloud+.58*edge+.4*terrace*(1.-variation))*(.53+seam*.47);
 coat*=.71+.42*smoothstep(.23,.5,band)+.22*smoothstep(.62,.73,band);
 coat+=vec3(.43,.65,.66)*((.09+.35*variation)*exp(-sq((band-.065)/.026))+.11*terrace);
 coat+=vec3(.88,.95,.81)*silk*energy*(.096+1.02*sq(f.fiber));
 return mix(base,coat,coverage*(layer>.5?.37:.92));
}
vec3 shadeSpecimen(vec3 p,vec3 n,vec3 rd,float mat){
 vec3 l=light(),v=-rd,h=normalize(l+v);
 float r=length(p.xz);
 vec3 radial=vec3(p.x,0.,p.z)/max(.0001,r);
 vec3 t=vec3(radial.z,0.,-radial.x),b=cross(n,t);
 float ang=atan(p.x,p.z+.000001)+yaw();
 float sh=calcShadow(p+n*.003,l);
 float ao=calcAO(p,n);
 float key=sat(dot(n,l))*sh;
 float fill=sat(dot(n,normalize(vec3(.83,.48,-.46))));
 vec3 flux=vec3(.145,.171,.207)+1.14*key+vec3(.26,.31,.37)*fill;
 if(mat==2.){
   vec2 clay=rot2(-yaw())*radial.xz*(.25+.47*r+.73*p.y);
   float grog=vnoise2(clay*211.);
   float grit=fbm2(clay*29.);
   float pit=smoothstep(.75,.95,grog);
   vec3 body=mix(vec3(.32,.185,.104),vec3(.77,.636,.46),grit+.23*n.y);
   return body*flux*ao*(.73+.46*grog-.64*pit)*(.67+.33*smoothstep(0.,.063,p.y));
 }
 vec2 uv=vec2(ang,meridian(p.y));
 vec3 pos=vec3(rot2(-yaw())*p.xz,p.y).xzy;
 float cloud=.54*melt(pos*11.)+.29*melt(pos*32.)+.17*melt(pos*97.);
 float dust=melt(pos*229.);
 float ripple=.55*melt(pos*vec3(34.,5.,34.))+.29*melt(pos*vec3(72.,16.,72.))+.16*melt(pos*157.);
 vec3 glass=mix(vec3(.003,.013,.061),vec3(.009,.113,.133),smoothstep(.22,.75,.6*cloud+.4*ripple));
 vec3 color=glass;
 float px=(uCamMode==1?.76:1.82)/uResolution.y;
 if(mat==1. && dot(radial,n)>0.){
    vec2 hv=vec2(dot(h,t),dot(h,b));
    vec2 offset=vec2(dot(rd,t),dot(rd,b))*vec2(1./max(.12,r),1.);
    Fan deep=growth(uv+.008*offset,r,1.,px);
    Fan top=growth(uv+.002*offset,r,0.,px);
    color=mineral(deep,color,hv,key,1.,cloud);
    color=mineral(top,color,hv,key,0.,cloud);
    color=mix(glass,color,smoothstep(.18,.34,p.y)*(1.-smoothstep(1.17,1.34,p.y+.09*(ripple-.5))));
 }else if(mat==3.) {
    float pooling=smoothstep(.42,.54,r+.023*cloud);
    color=mix(glass*.24,vec3(.083,.19,.134),pooling*cloud);
    color*=.46+.54*smoothstep(.23,.47,r);
 }
 // Fine trapped gas inclusions under the clear coat.
 vec3 cell=pos*62.;
 vec3 index=floor(cell);
 vec2 id=index.xz+index.y*17.;
 vec3 local=fract(cell)-(.23+.54*vec3(hash22(id),hash12(id+9.)));
 float size=.061+.127*hash12(id-4.);
 float inclusion=(1.-smoothstep(.44*size,size+.026,length(local)))*smoothstep(.28,.64,cloud);
 color+=vec3(.064,.098,.09)*inclusion;
 float lip=smoothstep(1.451,1.493,p.y+.014*(cloud-.5));
 color=mix(color,vec3(.69,.38,.147),lip);
 float depth=mat==1.&&dot(radial,n)<0.?.08+.92*smoothstep(1.35,1.49,p.y):1.;
 vec3 ns=normalize(n+t*(.034*(ripple-.5)+.013*(dust-.5))+b*(.035*(cloud-.5)+.012*(dust-.5)));
 vec3 refl=reflect(rd,ns);
 float F=.045+.83*pow(sat(1.-dot(ns,v)),5.);
 float panel=exp(-sq((refl.x+.82)/.145)-sq((refl.y-.36)/.52))*smoothstep(.04,.41,refl.z);
 float strip=exp(-sq((refl.x-.90)/.068)-sq((refl.y-.1)/.51))*smoothstep(-.33,.01,refl.z);
 vec3 env=vec3(.074,.12,.16)*(.75+.67*refl.y)+vec3(1.1,1.,.9)*(1.6*panel+7.*exp(-sq(length(refl-l)/.2))*sh)+vec3(.57,.82,1.)*1.7*strip;
 // Reflection of a high broad window with a narrow break at its edge.
 vec3 w=normalize(vec3(-.86,.51,.41));
 vec3 u=normalize(cross(w,vec3(0,1,0)));
 vec2 window=vec2(dot(refl,u),dot(refl,cross(u,w)))/max(.01,dot(refl,w));
 float box=(1.-smoothstep(.22,.29,abs(window.x)))*(1.-smoothstep(.51,.65,abs(window.y)));
 box*=.32+.68*smoothstep(-.14,.25,window.y);
 box*=.31+.69*smoothstep(.0,.047,abs(window.x-.155));
 env+=vec3(4.5,4.8,5.1)*box;
 env+=vec3(.93,1.29,1.65)*exp(-sq((refl.z+.48)/.125))*smoothstep(.32,.82,refl.x);
 if(mat==3.){
    float wall=smoothstep(.015,.25,r-.20);
    env*=.2+.8*wall;
    env+=vec3(.51,.64,.71)*(.23+.77*wall)*(.6+.4*refl.y);
    // The concave meniscus reflects the widening foot, occluding the sky.
    vec3 atFoot=p+refl*max(.0,.27-p.y)/max(.08,refl.y);
    float blocked=1.-smoothstep(.19,.37,length(atFoot.xz));
    env=mix(env,vec3(.025,.18,.25)*(.51+cloud),blocked);
    env+=vec3(.6,.7,.75)*exp(-sq((refl.y-.65)/.09))*smoothstep(.41,.53,r);
 }
 if(mat==1.)color*=.36+.64*smoothstep(.114,.198,p.y);
 return depth*ao*(color*flux*(1.-F)*(.9+.2*dust)+F*env);
}

// ACES Filmic Tone Mapping (Krzysztof Narkowicz)
vec3 acesToneMap(vec3 x) {
    x = max(x, vec3(0.0));
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)), 0.0, 1.0);
}

vec3 renderSample(vec2 offset) {
    vec3 eye, at;
    float focal;

    if (uCamMode == 1) {
        // ~2.5x Macro close-up directly onto impinging willemite crystal fans
        // on the curved porcelain bottle shoulder
        eye = vec3(0., 1.04, 1.86);
        at  = vec3(0.02, 0.80, 0.42);
        focal = 4.26;
    } else {
        // Hero 3/4 ceramic gallery view showing full crystalline bottle silhouette,
        // overlapping willemite rosettes, and glassy runoff pool in kiln catch saucer
        eye = vec3(0., 2.04, 3.92);
        at  = vec3(0.0, 0.679, 0.0);
        focal = 4.29;
    }

    vec3 fwd = safeNorm(at - eye);
    vec3 right = safeNorm(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(right, fwd);
    float minRes = max(1.0, min(uResolution.y, uResolution.x * 0.75));
    vec2 uv = (2.0 * (gl_FragCoord.xy + offset) - uResolution) / minRes;
    vec3 rd = safeNorm(focal * fwd + uv.x * right + uv.y * up);

    float groundT = rd.y < -0.002 ? min(FAR, -eye.y / rd.y) : FAR;
    vec2 hit = traceScene(eye, rd, groundT);
    vec3 keyDir = light();

    if (hit.x < 0.0) {
        return shadeBench(eye + rd * groundT, keyDir, rd, uLightMode);
    }

    vec3 p = eye + rd * hit.x;
    vec3 n = calcNormal(p);
    return shadeSpecimen(p, n, rd, hit.y);
}

void main() {
    vec3 c0 = renderSample(vec2(-0.24, 0.18));
    vec3 c1 = renderSample(vec2(0.24, -0.18));
    vec3 lin = 0.5 * (c0 + c1);
    vec3 mapped = acesToneMap(lin * 0.96);
    vec3 srgb = pow(max(mapped, vec3(1e-6)), vec3(1.0 / 2.2));
    if (uLightMode == 1) {
        float g = dot(srgb, vec3(0.299, 0.587, 0.114));
        srgb = vec3(g);
    }
    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
