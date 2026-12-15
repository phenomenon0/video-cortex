#version 300 es
// Study 19: Fibrous Satin Spar Gypsum
// Antitaxial vein fragment with red mudstone and a loose cleavage flake.
// Kajiya-Kay longitudinal highlight. uOpen separates the flake and biases the lamp.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-minerals-lib-19-fibrous-satin-spar-gypsum
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;

uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265;
const float FAR = 18.0;

float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }
vec3 sat(vec3 x) { return clamp(x, 0.0, 1.0); }

// Hash without sine (David Hoskins)
float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p) {
    p = fract(p * 0.1031);
    p += dot(p, p.zyx + 31.32);
    return fract((p.x + p.y) * p.z);
}

float vnoise1(float x) {
    float i = floor(x);
    float f = x - i;
    float u = f * f * (3.0 - 2.0 * f);
    return mix(hash11(i), hash11(i + 1.0), u);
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

float vnoise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    vec3 u = f * f * (3.0 - 2.0 * f);
    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
    float nx00 = mix(n000, n100, u.x);
    float nx10 = mix(n010, n110, u.x);
    float nx01 = mix(n001, n101, u.x);
    float nx11 = mix(n011, n111, u.x);
    return mix(mix(nx00, nx10, u.y), mix(nx01, nx11, u.y), u.z);
}

float fbm3(vec3 p) {
    float s = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        s += a * vnoise3(p);
        p = p * 2.03 + vec3(13.1, 7.3, 19.7);
        a *= 0.5;
    }
    return s;
}

// Quadratic smooth min/max (Inigo Quilez)
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-5);
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}


float wall(vec2 yz){
    return .712-.13*yz.x+.094*(vnoise2(yz*5.)-.5)+.033*(vnoise2(yz*19.)-.5)+.011*(vnoise2(yz*57.)-.5);
}
float flakeZ(float x){return .626+.144*sat(uOpen)+.073*x;}
vec3 growth(vec3 p){
    return vec3(p.x,p.y+.168*sq(p.x)-.04*p.x,p.z-.046*p.x+.028*p.x*p.x);
}
// Overlapping growth packets, clipped by the same fracture front.
float packet(vec3 q,float z,float w,float top,float end,float tilt){
    float across=q.z-z;
    return max(abs(across)-w,max(q.y-top+tilt*across,-q.x-end));
}
vec2 mapScene(vec3 p){
    vec3 q=growth(p);
    float d;
    float r;
    float interfaceX=wall(p.yz);
     {
        q.z+=.009*(vnoise1(q.y*32.)-.5)+.018*(vnoise1(q.y*10.)-.5);
        q.y+=.007*(vnoise1(q.z*63.)-.5)+.021*(vnoise1(q.z*15.)-.5);
        if(q.x<-.07){
            q.x+=.108*(vnoise2(q.yz*9.)-.5)+.043*(vnoise2(q.yz*36.)-.5)+.019*(vnoise2(q.yz*96.)-.5);
        }
        q.y+=.016*(vnoise2(q.xz*vec2(3.,23.))-.5);
        q.x+=.039*(vnoise1(q.z*115.)-.5);
        d=packet(q,-.192,.207,.495,.89,-.18);
        d=min(d,packet(q,-.127,.128,.578,.806,.12));
        d=min(d,packet(q,-.21,.04,.609,.604,-.11));
        d=min(d,packet(q,.012,.115,.437,1.02,.17));
        d=min(d,packet(q,.129,.094,.411,.948,.09));
        d=min(d,packet(q,.211,.068,.356,.818,.24));
        d=min(d,packet(q,.28,.064,.249,.955,-.08));
        d=min(d,packet(q,.34,.052,.185,.742,.31));
        d=min(d,packet(q,.385,.034,.114,.615,.13));
        // Incomplete laminae and tapered breaks undercut the front of the vein.
        d=min(d,packet(q,-.031,.038,.504,.331,.27));
        d=min(d,packet(q,.087,.027,.446,.504,-.19));
        d=min(d,packet(q,.231,.022,.381,.218,.36));
        d=min(d,packet(q,.315,.018,.273,.448,.17));
        float split=abs(q.z-.155+.008*q.y)-.006+.014*abs(q.x+.49);
        d=max(d,-max(split,.273-q.y));
        d=max(d,p.x-interfaceX);
    }
     {
        vec3 b=p-vec3(.77,.23,0.);
        float chip=.093*(fbm3(p*vec3(8.,6.,6.))-.47)+.016*(vnoise3(p*43.)-.5);
        float outer=max(max(b.x+.31*b.y+.19*b.z-.227,b.x-.4*b.z-.24),
                        max(abs(b.z+.12*b.y)-.424,b.y+.29*b.z-.297));
        outer=max(outer,max(b.y-.35*b.z-.339,b.z+.54*b.x+.47*b.y-.48));
        r=max(outer+chip,interfaceX-p.x);
    }
    float f=p.z-flakeZ(p.x);
    float h=p.y+.055*sq(p.x+.22);
    float edge=.034*(vnoise1(h*66.)-.5)+.043*(vnoise1(f*64.)-.5);
    float fl=max(abs(f)-.054,max(h-.091+.29*f,abs(p.x+.217)-.397+edge+1.1*f));
    fl=min(fl,max(abs(f+.019)-.023,max(h-.127,abs(p.x+.26)-.292-edge)));
    float m=min(d,r);
    return vec2(max(min(m,fl),-p.y),fl<m?1.2:(d<r?1.:2.));
}

float mapDist(vec3 p) {
    return mapScene(p).x;
}

// Unit-sign tetrahedral SDF normal (Inigo Quilez)
vec3 calcNormal(vec3 p, float t) {
    float e = max(0.00048, 0.00032 * t);
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapDist(p + k.xyy * e) +
        k.yyx * mapDist(p + k.yyx * e) +
        k.yxy * mapDist(p + k.yxy * e) +
        k.xxx * mapDist(p + k.xxx * e)
    );
}

vec2 trace(vec3 ro, vec3 rd, float maxT) {
    float t = 0.02;
    float tPrev = t;
    for (int i = 0; i < 168; i++) {
        vec3 p = ro + rd * t;
        vec2 h = mapScene(p);
        float hitEps = max(0.00038, 0.00013 * t);
        if (h.x < hitEps) {
            if (h.x < 0.0 && i > 0) {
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
        t += clamp(h.x * 0.49, 0.00016, 0.22);
        if (t > maxT) break;
    }
    return vec2(maxT, -1.0);
}

float softShadow(vec3 p, vec3 l, float maxT) {
    float t = 0.025;
    float res = 1.0;
    for (int i = 0; i < 52; i++) {
        float h = mapDist(p + l * t);
        if (h < 0.001) return 0.05;
        res = min(res, clamp(8.0 * h / t, 0.05, 1.0));
        t += clamp(h * 0.68, 0.012, 0.14);
        if (t > maxT) break;
    }
    return res;
}

float calcAO(vec3 p, vec3 n) {
    float ao = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.016 * float(i * i);
        float d = mapDist(p + n * h);
        ao -= max(0.0, h - d) / max(h, 1e-4) * (0.26 / float(i));
    }
    return clamp(ao, 0.14, 1.0);
}


vec3 lamp;
vec3 shade(vec3 p,vec3 n,vec3 v,float id){
    vec3 l=normalize(lamp-p*.39);
    float sh=softShadow(p+n*.008,l,2.);
    float ao=calcAO(p,n);
    vec3 key=vec3(1.,.928,.82);
    float nl=sat(dot(n,l));
    if(id==2.){
        float beds=p.x+.11*p.y+.042*(fbm3(p*6.)-.5);
        float fiss=fbm3(vec3(beds*46.,p.yz*12.));
        float grit=vnoise3(p*205.);
        vec3 clay=mix(vec3(.068,.021,.014),vec3(.37,.117,.061),smoothstep(.24,.78,fiss+.21*(grit-.5)));
        float seam=abs(beds-.83+.023*(vnoise3(p*13.)-.5));
        clay=mix(clay,vec3(.74,.61,.45),.58*exp(-seam*201.)*smoothstep(.19,.54,fiss)+.22*smoothstep(.78,.97,grit));
        return clay*(.62+.7*grit)*ao*(.17+.99*nl*key*sh+.24*sat(n.y-n.z));
    }
    bool fl=id>1.1;
    vec3 q=fl?vec3(p.x,p.y+.055*sq(p.x+.22),p.z-flakeZ(p.x)):growth(p);
    vec3 t=fl?vec3(1.,-.11*(p.x+.22),.073):vec3(1.,.04-.336*p.x,.046-.056*p.x);
    float end=smoothstep(.37,.87,abs(dot(n,normalize(t))));
    float top=smoothstep(.38,.75,abs(n.y));
    vec2 a=q.zy+vec2(.06*q.y,-.08*q.z);
    vec2 strands=vec2(vnoise1(a.x*296.),vnoise1(a.y*296.));
    float hair=mix(strands.y,strands.x,top);
    float bundle=mix(vnoise1(a.y*52.),vnoise1(a.x*52.),top);
    float s=mix(a.y,a.x,top);
    float silk=vnoise2(vec2(q.x*3.3,s*148.));
    float split=smoothstep(.72,.96,vnoise2(vec2(q.x*2.4,s*102.)));
    float frost=fbm3(p*21.);
    // Cloudy microfractures scatter white light within the transparent packets.
    vec3 local=vec3(q.x,q.yz);
    float grit=vnoise3(local*vec3(175.,455.,455.));
    float fog=fbm3(local*vec3(4.,24.,24.));
    float crack=abs(q.x+.155+.087*(vnoise1(s*14.)-.5)+.067*(frost-.5)+.014*(grit-.5));
    float cloud=smoothstep(.4,.74,fog+.14*(grit-.5)+.24*(frost-.5)+.24*exp(-crack*32.)+.15*smoothstep(.59,.98,-p.x));
    float inclusions=smoothstep(.51,.78,frost+.2*(grit-.5));

    float stain=smoothstep(.48,.76,p.x+.18*(frost-.5));
    vec3 body=mix(vec3(.115,.159,.202),vec3(.66,.642,.565),.49*bundle+.44*frost);
    body=mix(body,vec3(.49,.235,.092),stain*.78);
    float micro=vnoise2(vec2(q.x*11.,s*612.));
    float plume=vnoise2(vec2(q.x*5.,s*71.));
    float frostLine=exp(-sq((q.x+.14+.092*(vnoise1(s*14.)-.5)+.04*(frost-.5))/.013));
    float rib=.41+.21*hair+.29*silk+.39*micro+.18*(plume-.5);
    float dirt=stain*smoothstep(.41,.73,frost+.25*(micro-.5));
    body=mix(body,vec3(.27,.092,.036),dirt);
    body*=1.-.37*frostLine*(.23+plume);
    float lateral=.38+.62*sat(n.y+.18*n.z);
    float plane=mix(lateral,1.,end);
    vec3 h=normalize(l+v);
    float theta=dot(h,normalize(t))+.105*(bundle-.5)+.069*(hair-.5)+.053*(plume-.5);
    float band=1.52*exp(-sq(theta/.032))+.48*exp(-sq(theta/.093));
    vec3 c=body*(.12+.52*key*sh*nl+.11*sat(n.y-n.z))*rib;
    c+=key*band*(.26+.74*sh)*(.29+.71*nl)*rib*rib*(1.-end)*plane*(1.-.67*dirt);
    c+=vec3(.9,.95,1.)*.16*exp(-sq(dot(normalize(t),normalize(v+vec3(-.55,.51,-.72)))/.12))*sat(n.y-n.z);
    float glint=exp(-sq((dot(h,normalize(t))+.125*(silk-.5))/.018));
    c+=key*glint*smoothstep(.51,.95,micro)*sh*nl*1.7;
    c+=key*(.06+.38*end)*frost*(.36+sh*nl);
    c+=vec3(.65,.78,1.)*.13*sat(n.y-n.z)*smoothstep(.36,.73,plume);
    c*=mix(.69,1.,plane)*(1.-.4*end+.55*end*vnoise3(p*174.));
    vec3 milk=vec3(.91,.91,.845)*(.15+.28*sh*nl+.095*n.y+.08*grit);
    c=mix(c,milk,.35*cloud);
    c+=vec3(.84,.90,1.)*(.029+.073*fog+.055*inclusions)*(.53+.47*sh)*(.42+.58*sat(n.y+.6));
    c+=key*sh*inclusions*max(0.,grit-.45)*.78;
    if(uLightMode==3)c+=key*(.13+.49*abs(q.z)+.33*end)*rib;
    return c*ao*ao*(1.-.48*split)*(.55+.45*smoothstep(.0,.14,p.y));
}
vec3 floorShade(vec3 p){
    float sh=softShadow(p+vec3(0,.004,0),normalize(lamp-p*.39),3.);
    float contact=smoothstep(.0,.15,mapDist(p+vec3(0,.01,0)));
    float slate=.72+.36*vnoise2(p.xz*4.)+.14*vnoise2(p.xz*67.)+.11*hash12(floor(p.xz*442.));
    return vec3(.049,.061,.078)*slate*(.32+.68*sh)*(.20+.80*contact)*(.28+.72*exp(-.44*dot(p.xz,p.xz)));
}

// Krzysztof Narkowicz ACES filmic curve
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return sat((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)));
}


vec3 render(vec2 off){
    vec3 at=uCamMode==1?vec3(-.505,.36,.094):vec3(-.018,.223,.04);
    vec3 eye=at+normalize(vec3(-.57,.79,1.))*3.82;
    vec3 f=normalize(at-eye),r=normalize(cross(f,vec3(0,1,0))),u=cross(r,f);
    vec2 uv=(gl_FragCoord.xy+off-uResolution*.5)/min(uResolution.y,.75*uResolution.x);
    vec3 rd=normalize(f*(uCamMode==1?4.95:1.87)+r*uv.x+u*uv.y);
    float g=-eye.y/rd.y;
    vec2 hit=trace(eye,rd,g);
    if(hit.y<0.)return floorShade(eye+rd*g);
    vec3 p=eye+rd*hit.x;
    return shade(p,calcNormal(p,hit.x),-rd,hit.y);
}
void main(){
    float phase=6.28318530718*fract((mod(uTime,3.)-1.2)/3.);
    float sw=sin(phase)+.36*sat(uOpen);
    lamp=vec3(.79+1.22*sw,1.86,.81+.37*cos(phase));
    if(uLightMode==2)lamp=vec3(-2.2+.62*sw,.7,.59);
    if(uLightMode==3)lamp=vec3(.51+1.1*sw,.92,-2.);
    vec3 c=acesToneMap(.5*(render(vec2(-.23,.17))+render(vec2(.23,-.17))));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(c,vec3(1./2.2)),1.);
}
