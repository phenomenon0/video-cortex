#version 300 es
// Arcane channeling beam | vfx_palette 06
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-vfx_palette-lib-06-arcane-channeling-beam
// Original palette, glyphs and utilities retained. Hash: David Hoskins.
// SDF primitives and tetrahedral normal: Inigo Quilez. ACES fit: Krzysztof Narkowicz.
// See THIRD_PARTY_NOTICES.md and credit.md for provenance and look reference.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ============================================================================
// UNIFIED ARCANE PALETTE (LOCKED)
// ============================================================================
const vec3 COL_OBSIDIAN  = vec3(0.03, 0.05, 0.12);
const vec3 COL_COBALT    = vec3(0.08, 0.32, 0.98);
const vec3 COL_CYAN      = vec3(0.10, 0.85, 1.00);
const vec3 COL_GOLD      = vec3(1.00, 0.68, 0.18);
const vec3 COL_WHITEGOLD = vec3(1.00, 0.96, 0.86);

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// Scene layout constants
const float BEAM_Y    = 0.87;
const float EMITTER_X = -1.85;
const float RING1_X   = -0.15;
const float RING2_X   = 1.25;
const float RING1_R   = 0.64;
const float RING2_R   = 0.53;

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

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

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i + vec2(0.0, 0.0));
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise2(p);
        p = m * p * 2.03 + vec2(13.7, 7.1);
        a *= 0.5;
    }
    return v;
}

float sdTorusX(vec3 p, vec2 t) {
    vec2 q = vec2(length(p.yz) - t.x, p.x);
    return length(q) - t.y;
}

float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float sdSegment2D(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-5), 0.0, 1.0);
    return length(pa - ba * h);
}

// Crisp geometric arcane glyph inside [-1, 1]^2 cell
float arcaneGlyph(vec2 uv, float seed) {
    float g = 1e5;
    int idx = int(floor(fract(seed) * 6.0));
    if (idx == 0) {
        // 4-point arcane star
        vec2 a = abs(uv);
        g = min(sdSegment2D(a, vec2(0.0, 0.58), vec2(0.18, 0.18)),
                sdSegment2D(a, vec2(0.58, 0.0), vec2(0.18, 0.18)));
    } else if (idx == 1) {
        // Diamond + vertical axis
        vec2 a = abs(uv);
        g = sdSegment2D(a, vec2(0.0, 0.55), vec2(0.42, 0.0));
        g = min(g, sdSegment2D(uv, vec2(0.0, -0.62), vec2(0.0, 0.62)));
    } else if (idx == 2) {
        // Double chevron sigil
        vec2 a = vec2(abs(uv.x), uv.y);
        g = sdSegment2D(a, vec2(0.0, 0.52), vec2(0.45, -0.05));
        g = min(g, sdSegment2D(a, vec2(0.0, 0.05), vec2(0.42, -0.52)));
    } else if (idx == 3) {
        // Arcane H-rune / gate
        vec2 a = vec2(abs(uv.x), uv.y);
        g = sdSegment2D(a, vec2(0.32, -0.52), vec2(0.32, 0.52));
        g = min(g, sdSegment2D(uv, vec2(-0.34, 0.08), vec2(0.34, -0.08)));
        g = min(g, sdSegment2D(uv, vec2(-0.38, 0.50), vec2(0.38, 0.50)));
    } else if (idx == 4) {
        // Circle + cross
        g = abs(length(uv) - 0.36);
        g = min(g, sdSegment2D(uv, vec2(-0.48, 0.0), vec2(0.48, 0.0)));
        g = min(g, sdSegment2D(uv, vec2(0.0, -0.52), vec2(0.0, 0.52)));
    } else {
        // Crescent + inner dot
        g = abs(length(uv - vec2(-0.08, 0.0)) - 0.38);
        g = max(g, -(length(uv - vec2(0.16, 0.0)) - 0.32));
        g = min(g, length(uv - vec2(0.20, 0.0)) - 0.08);
    }
    return g;
}

// ============================================================================
vec3 acesFilm(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// ============================================================================
float phase, spin, aperture, scaleR;
const vec3 amber=vec3(1.,.35,.055), blue=vec3(.012,.105,1.);
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float pulse(float x){return exp(5.5*(cos((x+1.78)*1.27-spin)-1.));}
float angle(vec2 p){return atan(p.y,p.x+1e-8);}
float band(float x,float r,float w,float h,float b){
    vec2 d=abs(vec2(x,r))-vec2(w,h)+b;
    return min(max(d.x,d.y),0.)+length(max(d,0.))-b;
}
vec2 pick(vec2 a,float d,float m){return d<a.x?vec2(d,m):a;}
float rotor(bool second){return (second?-1.:1.)*spin*.25+.16;}
vec2 field(vec3 p){
    float r=length(p.yz);
    bool second=p.x>.55;
    float R=(second?RING2_R:RING1_R)*scaleR;
    float x=p.x-(second?RING2_X:RING1_X);
    float v=r-.865*R;
    vec2 h=vec2(band(x,v,.046,.122*R,.009),2.);
    h=pick(h,band(x,abs(v)-.119*R,.059,.017,.007),1.);
    h=pick(h,band(x,r-R,.029,.012,.004),1.);
    if(abs(x)<.22){
        vec2 u=abs(rot2(rotor(second))*p.yz);
        vec2 k=vec2(max(u.x,u.y)-.89*R,min(u.x,u.y));
        float gem=dot(abs(k),vec2(.46,.888));
        h=pick(h,max(abs(x)-.067,gem-.076*R)-.006,1.);
        h=pick(h,max((abs(x)+.66*gem-.089)*.8,gem-.044*R)-.002,3.);
    }else h.x=min(h.x,abs(x)-.1);
    // A flared socket and six swept vanes grow from the same hub.
    float e=p.x-EMITTER_X;
    if(e<.65){
        float profile=.195+.22*e;
        h=pick(h,band(e+.11,r-profile,.255,.041,.016)*.81,2.);
        h=pick(h,sdTorusX(vec3(e-.14,p.yz),vec2(.226,.034)),1.);
        h=pick(h,sdTorusX(vec3(e+.246,p.yz),vec2(.14,.026)),1.);
        h=pick(h,band(e+.39,r,.065,.127,.028),1.);
        float a=mod(angle(p.yz)+PI/6.,PI/3.)-PI/6.;
        float t=clamp((e+.29)/.63,0.,1.);
        vec3 blade=vec3(e-.025,r-(.17+t*(.11+.13*t+.04*aperture)),a*r);
        h=pick(h,(sdBox(blade,vec3(.314,.038-.033*t,.055-.053*t))-.007)*.67,1.);
    }else h.x=min(h.x,e-.4);
    return h;
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);float d=.001;
    return normalize(k.xyy*field(p+k.xyy*d).x+k.yyx*field(p+k.yyx*d).x+
                     k.yxy*field(p+k.yxy*d).x+k.xxx*field(p+k.xxx*d).x);
}
vec3 metal(vec3 p,vec3 ray,float id){
    vec3 n=normalAt(p),ref=reflect(ray,n);
    bool second=p.x>.55, socket=p.x< -1.;
    float R=(second?RING2_R:RING1_R)*scaleR;
    float x=p.x-(second?RING2_X:RING1_X);
    float r=length(p.yz),a=angle(p.yz)-rotor(second);
    vec3 key=normalize(uLightMode==2?vec3(-1.,.14,.6):uLightMode==3?vec3(.2,.4,-1.):vec3(.58,.94,-.35));
    float diffuse=max(0.,dot(n,key));
    float ao=.4+.6*clamp(field(p+n*.042).x/.042,0.,1.);
    float facing=clamp(dot(n,-ray),0.,1.);
    float grain=vnoise2(vec2(r*530.+p.x*150.,sin(4.*a)*4.));
    float mottling=fbm2(vec2(49.*p.x+21.*r,24.*sin(4.*a)));
    grain+=.54*(mottling-.5);
    float light=.026+.16*diffuse+1.8*bell((ref.y-.68)/.17)+.71*bell((ref.z+.73)/.11)
                +2.1*bell((ref.y+.29)/.045)+.35*bell((ref.x-.74)/.19);
    vec3 c=(id==1.?amber:COL_OBSIDIAN)*light*(.45+.65*grain);
    float inner=max(0.,dot(n.yz,-p.yz/max(r,.00001)));
    c+=mix(blue,COL_CYAN,.36)*(inner*.14+pow(inner,12.)*.45)*(.66+pulse(p.x));
    c+=COL_GOLD*(.25*pow(1.-facing,4.)+.15*diffuse);
    if(id==3.){
        vec2 axis=rot2(rotor(second))*p.yz;
        float cut=abs(max(abs(axis.x),abs(axis.y))-.89*R);
        float brilliance=.08+.86*max(0.,dot(n,normalize(vec3(.33,.84,.53))));
        c=mix(blue*.23,COL_CYAN,brilliance)*(.46+1.25*pulse(p.x))
          +COL_WHITEGOLD*.67*bell(cut/.002);
    }
    if(!socket){
        float seg=a*20./TAU+.5;
        float idx=mod(floor(seg),5.);
        float g=arcaneGlyph(vec2((fract(seg)-.5)*1.7,(r/R-.865)*8.6),idx*.371+(second?.23:0.));
        float inscription=(1.-smoothstep(.035,.101,g))*(idx==0.?0.:1.);
        if(id==2. && abs(n.x)>.94){
            float rim=abs(r/R-.865);
            float edge=bell((rim-.087)/.0038);
            float tick=bell((rim-.075)/.009)*smoothstep(.4,.95,cos(160.*a));
            c*=.44;
            c+=amber*(.38*edge+.64*tick);
            c+=mix(amber,COL_GOLD,.54)*(.25*exp(-g*6.)+inscription*(.91+pulse(p.x)));
        }
        if(id==1. && abs(x)<.033 && r>R*.97)c+=amber*(.12+1.6*bell(x/.005))*(.55+.45*cos(80.*a));
    } else if(id==2.)c+=amber*(.25+1.8*bell((p.x-EMITTER_X+.075)/.009));
    if(uLightMode==1)return vec3(.075+.38*diffuse+.13*inner+.06*light)*ao;
    return c*ao;
}
// Project the flux onto the plane normal to the sightline through the axis.
// The packet and the collar discharge share one propagation coordinate.
vec3 flux(vec3 o,vec3 d,float endT,bool mirror){
    float t=-dot(o.yz,d.yz)/dot(d.yz,d.yz);
    vec3 p=o+t*d;
    float x=p.x,s=x-EMITTER_X-.095;
    float y=dot(p.yz,normalize(vec2(-d.z,d.y)));
    float vis=smoothstep(-.045,.045,endT-t)*smoothstep(-.09,.105,s);
    float focus=bell((x-RING1_X)/.29)+bell((x-RING2_X)/.26);
    float power=pulse(x);
    float width=(1.+aperture*.46)*(1.-.43*focus)*(.82+.42*power);
    float u=x*1.27-spin;
    float Y=y/width;
    vec3 c=vec3(0);
    if(vis>0.){
        vec2 advect=vec2(cos(u)*4.+Y*5.,sin(u)*4.+Y*9.);
        float flow=fbm2(advect);
        float curl=fbm2(advect*vec2(2.3,3.7)+flow*3.5)-.48;
        float h=Y+.030*(flow-.47)+.008*curl;
        float energy=.62+power;
        c=COL_WHITEGOLD*bell(h/.015)*3.6+COL_CYAN*bell(h/.037)*.95+
          blue*(1.1*exp(-abs(h)*16.)+.12*exp(-abs(y)*5.))*energy;
        if(!mirror && abs(Y)<.46){
            for(int i=0;i<7;i++){
                float f=float(i);
                float a=(i<4?2.:-3.)*u+f*2.39+.56*sin(3.*u+f)+1.13*(flow-.5)+.39*curl;
                float path=(.107+.014*f)*sin(a)*smoothstep(.0,.48,s);
                float delta=abs(Y-path);
                float hot=.5+.5*cos(a+1.7*f);
                c+=mix(blue,COL_CYAN,hot*.75)*energy*(.15+.85*hot)*
                   (.9*bell(delta/.0039)+.33*exp(-delta*49.)
                     +.34*bell((Y-path*.81+curl*.055)/.0035));
            }
        }
        c+=blue*bell((abs(Y)-.11-flow*.095+curl*.06)/.064)*(.21+.8*abs(curl))*energy;
        c*=vis*exp(-.28*abs(Y));
    }
    for(int i=0;i<3;i++){
        float X=i==0?EMITTER_X+.15:i==1?RING1_X:RING2_X;
        vec3 l=vec3(X,0,0)-o;
        float z=dot(l,d);
        float dist=length(l-z*d);
        float gain=.38+1.5*pulse(X);
        if(i==0){
            float spokes=pow(abs(cos(3.*angle((l-z*d).xy)+spin)),14.);
            c+=smoothstep(-.16,.08,endT-z)*(.7+gain)*(COL_WHITEGOLD*3.*bell(dist/.059)+
               amber*(2.4*exp(-dist*10.)+.57*spokes*exp(-dist*8.)));
        }
        else{
            float R=(i==1?RING1_R:RING2_R)*scaleR;
            float plane=(X-o.x)/min(-.0001,d.x);
            float rad=length(o.yz+plane*d.yz);
            if(plane>0. && plane<endT){
                float theta=angle(o.yz+plane*d.yz)-rotor(i==2);
                float arc=.5+.5*cos(4.*theta);
                c+=gain*(blue*.13*bell(rad/(R*.66))+COL_CYAN*(.15+.85*arc)*
                    (bell((rad-R*.68)/.005)+.5*bell((rad-R*.64)/.003)+.31*exp(-abs(rad-R*.69)*32.)));
                c+=amber*.18*exp(-abs(rad-.89*R)*19.);
            }
            c+=gain*COL_CYAN*.21*exp(-dist*8.)*smoothstep(-.1,.1,endT-z);
        }
    }
    return c;
}
vec3 sparks(vec3 o,vec3 d,float stop){
    vec3 sum=vec3(0);
    for(int i=0;i<84;i++){
        float f=float(i);
        float life=fract(phase+hash11(f+41.));
        float h=hash11(f*7.21),a=TAU*hash11(f*3.19)+life*1.9;
        float X=i<28?EMITTER_X+.21:i<56?RING1_X:RING2_X;
        float r=(i<28?.09:.32)+life*(.24+h*.38);
        vec3 l=vec3(X+life*(.32+h*.97),cos(a)*r-.32*life*life,sin(a)*r)-o;
        float t=dot(l,d);
        if(t<stop && l.y+o.y>-.85){
            vec3 v=l-d*t;
            float dist=length(v);
            float env=sq(sin(PI*life))*smoothstep(-.85,-.74,l.y+o.y);
            sum+=env*(COL_GOLD*2.8*bell(dist/(.003+.005*h))+amber*.36*exp(-dist*62.));
        }
    }
    return sum;
}
vec3 stage(vec3 o,vec3 d,float t){
    float cloud=fbm2(d.xy*8.+fbm2(d.xy*5.));
    vec3 sky=COL_OBSIDIAN*.062+blue*(.008+.115*cloud*cloud)*bell((d.y+.13)*7.);
    if(uLightMode==3)sky+=COL_CYAN*.16*bell((d.x+.53)*4.);
    if(t>20.)return sky;
    vec3 p=o+d*t;
    vec2 q=p.xz;
    vec2 tile=rot2(.34)*q*.76;
    vec2 edge=.5-abs(fract(tile)-.5);
    float seam=smoothstep(.002,.014,min(edge.x,edge.y));
    float wet=fbm2(q*2.1);
    float patina=fbm2(q*vec2(15.,41.)+wet*6.);
    wet=.68*wet+.32*patina;
    vec2 ripple=vec2(fbm2(q*vec2(8,36)),fbm2(q*vec2(14,57)+32.))-.47;
    vec3 bounce=normalize(vec3(d.x,-d.y,d.z)+vec3(ripple*(.077+.15*patina),0.));
    vec3 c=COL_OBSIDIAN*(.014+.26*wet*patina)+blue*.028*exp(-abs(p.z)*1.8);
    c+=COL_CYAN*.088*exp(-abs(p.z)*1.75)*sq(patina)*(.55+pulse(p.x));
    c+=COL_CYAN*.046*bell((min(edge.x,edge.y)-.012)/.004)*wet;
    c+=flux(p,bounce,25.,true)*(.041+.31*smoothstep(.29,.72,wet));
    for(int i=0;i<3;i++){
        float X=i==0?EMITTER_X:i==1?RING1_X:RING2_X;
        vec2 v=q-vec2(X,0.);
        float dist=length(v);
        c*=1.-.66*bell(dist/.41);
        c+=amber*(.06+.24*pulse(X))*exp(-abs(v.x)*6.-abs(v.y)*1.5);
        float polar=angle(v)*20./TAU;
        float glyph=arcaneGlyph(vec2(fract(polar)-.5,(dist-.52)*5.2)*1.7,mod(floor(polar),20.)*.371);
        float flare=exp(-abs(v.x+.16*ripple.x)*8.-abs(v.y)*1.14);
        c+=amber*flare*(.11+.31*pulse(X))*patina;
        c+=amber*.11*(bell((dist-.43)/.004)+bell((dist-.625)/.003))*(.4+.6*wet);
        c+=amber*(.14*bell(glyph/.069)+.14*bell((dist-.64)/.005))*(.32+pulse(X));
    }
    c*=.31+.69*seam;
    if(uLightMode==1)c=vec3(.065+.087*wet)*(.43+.57*seam);
    return mix(c,sky,smoothstep(7.,16.,t));
}
vec3 render(vec2 pixel){
    phase=fract(uTime/3.);spin=phase*TAU;aperture=clamp(uOpen,0.,1.);scaleR=1.+.14*aperture;
    vec2 uv=(pixel-.5*uResolution)/uResolution.y;
    bool macro=uCamMode==1;
    vec3 o=macro?vec3(1.63,.59,1.46):vec3(4.36,2.03,6.15);
    vec3 target=macro?vec3(-.15,.038,0.):vec3(-.16,-.20,0.);
    vec3 fw=normalize(target-o),rt=normalize(cross(fw,vec3(0,1,0)));
    vec3 d=normalize(fw*(macro?1.61/scaleR:2.67)+rt*uv.x+cross(rt,fw)*uv.y);
    float floorT=d.y<-.001?(-BEAM_Y-o.y)/d.y:99.;
    float t=(.9-o.z)/d.z;
    float stop=min(floorT,(-.9-o.z)/d.z);
    vec3 c=vec3(0);bool hit=false;
    for(int i=0;i<100;i++){
        if(t>stop)break;
        vec3 p=o+t*d;vec2 h=field(p);
        if(h.x<.00045){hit=true;c=metal(p,d,h.y);break;}
        t+=h.x*.88;
    }
    if(!hit){t=floorT;c=stage(o,d,t);}
    if(uLightMode!=1)c+=flux(o,d,t,false)+sparks(o,d,t);
    else {
        float tc=-dot(o.yz,d.yz)/dot(d.yz,d.yz);
        vec3 axis=o+tc*d;
        float radius=(.035+.019*aperture)*(.86+.28*pulse(axis.x));
        float r=length(axis.yz)/radius;
        float mask=(1.-smoothstep(.92,1.06,r))*smoothstep(-.02,.02,t-tc)*smoothstep(-1.76,-1.68,axis.x);
        c=vec3(mix(dot(c,vec3(.299,.587,.114)),.12+.32*sqrt(max(0.,1.-r*r)),mask));
    }
    c=acesFilm(max(c,vec3(0.))*.86+vec3(.003));
    return pow(c,vec3(.454545));
}
void main(){
    vec2 offset=vec2(.24,.19);
    fragColor=vec4(.5*(render(gl_FragCoord.xy+offset)+render(gl_FragCoord.xy-offset)),1.);
}
