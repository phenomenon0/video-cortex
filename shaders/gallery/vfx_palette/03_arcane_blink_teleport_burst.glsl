#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// Locked Unified Arcane Palette
const vec3 COL_FLOOR = vec3(0.03, 0.05, 0.12);
const vec3 COL_COBALT = vec3(0.08, 0.32, 0.98);
const vec3 COL_CYAN = vec3(0.10, 0.85, 1.00);
const vec3 COL_GOLD = vec3(1.00, 0.68, 0.18);
const vec3 COL_CORE = vec3(1.00, 0.96, 0.86);

const float PI = 3.14159265;
const float TAU = 6.28318530;

// -----------------------------------------------------------------------------
// Math & Noise Helpers
// -----------------------------------------------------------------------------

mat2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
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

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; ++i) {
        v += a * noise2(p);
        p = m * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

float sdSeg2(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a;
    vec2 ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-5), 0.0, 1.0);
    return length(pa - ba * h);
}

float sdRune(vec2 p, float kind) {
    int k = int(mod(floor(kind), 4.0));
    if (k == 0) {
        // 4-point concave arcane star / diamond
        vec2 q = abs(p);
        float d1 = sdSeg2(q, vec2(0.0, 0.38), vec2(0.11, 0.11));
        float d2 = sdSeg2(q, vec2(0.11, 0.11), vec2(0.38, 0.0));
        float d3 = abs(length(p) - 0.08);
        return min(min(d1, d2), d3);
    } else if (k == 1) {
        // Hourglass / Gemini arcane sigil
        vec2 q = abs(p);
        float topBar = sdSeg2(q, vec2(0.0, 0.34 - 0.12 * q.x), vec2(0.28, 0.30));
        float waist = sdSeg2(q, vec2(0.17, 0.31), vec2(0.09, 0.0));
        float crossBar = sdSeg2(q, vec2(0.0, 0.0), vec2(0.12, 0.0));
        return min(min(topBar, waist), crossBar);
    } else if (k == 2) {
        // Runic diamond with inner dot
        vec2 q = abs(p);
        float dDia = abs((q.x + q.y) - 0.34) * 0.7071;
        float dDot = abs(length(p) - 0.07);
        return min(dDia, dDot);
    } else {
        // Arcane ring with cross-ticks
        float dRing = abs(length(p) - 0.25);
        vec2 q = abs(p);
        float dTick = min(
            sdSeg2(q, vec2(0.18, 0.0), vec2(0.36, 0.0)),
            sdSeg2(q, vec2(0.0, 0.18), vec2(0.0, 0.36))
        );
        return min(dRing, dTick);
    }
}

vec3 acesToneMap(vec3 x) {
    x = max(x, vec3(0.0));
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)), 0.0, 1.0);
}

// Arcane blink. Original rune vocabulary and palette retained.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-vfx-palette-lib-03-arcane-blink-teleport-burst
// David Hoskins hash and Krzysztof Narkowicz filmic fit, see THIRD_PARTY_NOTICES.md.
float t,ph,px,charge,flash,openAmt;
const vec3 amber=COL_GOLD*vec3(1.,.53,.21);
const vec3 blue=COL_COBALT*vec3(.16,.39,1.);
const vec3 ice=COL_CYAN*vec3(.39,.82,1.);
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float line(float x,float w){
    float k=sqrt(w*w+px*px*.42);
    return bell(x/k)*w/k;
}
vec2 unit(float a){return vec2(cos(a),sin(a));}

// Thin inlaid astrolabe, projected onto the stone plane.
vec3 seal(vec2 p){
    float r=length(p),a=atan(p.y,p.x+1e-7);
    float s=a*16./TAU+.5;
    float id=floor(s), local=(fract(s)-.5)*TAU/16.;
    vec2 q=r*unit(local);
    float d=sdRune((q-vec2(1.348,0))/.264,id+8.)*.264;
    float tick=abs(fract(8.*s+.5)-.5)*TAU/128.*r;
    float rays=line(tick,.004)*(1.-smoothstep(.009,.016+.029*bell(local/.037),abs(r-1.535)));
    float mark=abs(abs(q.x-1.102)+abs(q.y)*.66-.118);
    float filigree=line(mark,.006)+line(r-1.22,.008)+line(r-1.474,.005)+line(r-1.603,.004)*.6;
    float flux=.62+.38*sin(4.*a+ph);
    vec3 c=amber*(.25+.7*charge+.44*flash+.25*openAmt)*
        ((.37+.8*flux)*(filigree+rays)+1.8*line(d,.008)+.25*bell(d/.024)+.063*bell((r-1.32)/.23));
    float f=fbm2(rot2(-ph-3.*r)*p*3.5);
    float edge=r+.095*(f-.46);
    c+=blue*(.09+charge)*(.18+f*f*1.6)*bell((edge-.7)/.32);
    c+=ice*(.2+charge)*(.2+f)*(line(edge-.977,.014)+.17*bell((edge-.93)/.092));
    c+=amber*line(r-1.025,.006)*(.7+.6*flux);
    float age=clamp((t-.348)*3.,0.,1.);
    float wave=edge-(.06+2.06*(1.-sq(1.-age)));
    c+=ice*sq(sin(PI*age))*(line(wave,.018)+.25*bell(wave/.09))*(.16+1.6*f);
    return c*smoothstep(.18,.42,r);
}

// Wet obsidian, broken reflection of the shaft in puddles.
vec3 stage(vec2 p){
    vec2 uv=rot2(.48)*p/1.36+.36;
    vec2 e=.5-abs(fract(uv)-.5);
    float joint=min(e.x,e.y);
    float tile=hash12(floor(uv));
    float pool=smoothstep(.32,.64,fbm2(p*1.6));
    float n=fbm2(p*9.+tile);
    float grain=noise2(82.*p);
    float h=.037*smoothstep(.006,.035,joint)+(.028*n+.002*grain)*(1.-.83*pool);
    vec3 N=normalize(vec3(-dFdx(h),-dFdy(h),px));
    vec3 L=normalize(uLightMode==2?vec3(.89,.42,.12):uLightMode==3?vec3(-.15,1.,.28):vec3(-.55,.6,.58));
    float r=length(p);
    float highlight=pow(max(0.,dot(N,normalize(L+vec3(0,-.9,.44)))),12.);
    vec3 c=COL_FLOOR*(.055+.13*tile+.18*max(0.,dot(N,L)))*(.68+.62*n);
    c+=vec3(.065,.13,.29)*highlight*(.06+.28*pool);
    float mirror=bell((p.x+.44*N.x)/(.11+.19*abs(p.y)))*smoothstep(-.1,.25,p.y)*exp(-abs(p.y)*.94);
    c+=blue*(.18+charge+flash)*(.6+pool)*mirror*(.18+1.8*grain*n);
    c+=amber*.026*bell((r-1.36)/.24)*(.4+charge);
    c*=.24+.76*smoothstep(.003,.014,joint);
    return c*exp(-.042*r*r)+vec3(.003,.005,.014)+seal(p);
}

// Projected filament bundles. Their Gaussian cross sections integrate
// optical depth through each sheet along the viewing direction.
float path(float u,float k){
    float a=(6.75+.87*k)*u-ph+2.29*k+1.05+.32*sin(5.*u+ph);
    return (1.46-.45*k)*sin(a)*sin(PI*u)*(.58+.56*charge)+.43*u*u-.19*u;
}
vec3 stream(vec2 p,float k){
    float height=2.32+.35*charge-.21*k+.18*openAmt;
    float u=clamp(p.y/height,0.,1.);
    float taper=sin(PI*u);
    float slope=(path(u+.002,k)-path(u-.002,k))/(.004*height);
    float x=(p.x-path(u,k))*inversesqrt(1.+2.6*slope*slope/(3.9+slope*slope));
    float w=.026+.245*taper*(.66+.34*sin(u*13.-ph+k));
    vec2 flow=vec2(u*8.,x*3.)+unit(ph+k)*.84+17.*k;
    float eddy=fbm2(flow);
    float z=x/w+1.8*(eddy-.49);
    float fib=fbm2(vec2(7.*z,u*15.)+unit(ph)*1.2);
    float plume=1.-exp(-3.4*fib*fib*bell(z*.94));
    vec3 c=blue*(plume*1.38+.094*bell(z*.46));
    c+=ice*bell(z*1.65)*sq(fib)*1.24;
    for(int j=0;j<5;j++){
        float b=float(j);
        float v=(b-2.)*.48+.36*sin(13.*u+b*4.-ph)+.29*(fib-.5);
        float edge=(z-v)*w;
        float heat=sq(.52+.48*cos(17.*u-2.*ph+b*3.7));
        c+=mix(ice,COL_CORE,.43*heat)*(.09+heat)*(
            line(edge,.007+.008*heat)+.26*bell(edge/.031));
    }
    float front=1.-smoothstep(.28,1.,u);
    float surge=bell((u-1.+smoothstep(.04,.39,t))/.25)*smoothstep(.01,.13,t)*(1.-smoothstep(.39,.52,t));
    return c*(.24+.68*charge+surge+.27*openAmt)*(.54+.46*front)*(1.-.57*k)*
        smoothstep(0.,.055,u)*(1.-smoothstep(.75,1.,u));
}

vec3 sparks(vec2 p){
    vec3 c=vec3(0);
    for(int i=0;i<115;i++){
        float b=float(i);
        float h=hash11(b+71.),v=hash11(b+17.6),j=hash11(b+5.1);
        float f=fract(t-.337-.087*j);
        vec2 velocity=vec2((h-.5)*5.2,1.5+4.18*v);
        vec2 pos=f*(velocity-vec2(0,3.2*f));
        vec2 axis=velocity-vec2(0,6.4*f);
        float fade=smoothstep(.0,.062,f)*(1.-smoothstep(.19,.55,f))*smoothstep(.02,.16,pos.y);
        if(i<45){
            f=fract(t+(i<7?(b+.4)/7.:h));
            pos=vec2(path(f,mod(b,2.))+(j-.5)*1.07,f*2.69);
            axis=vec2(.09,.42);
            fade=sin(PI*f)*(.42+.58*charge);
        }
        vec2 q=p-pos;
        if(dot(q,q)>.08)continue;
        float d=sdSeg2(q,vec2(0),-axis*(.009+.023*j));
        if(i<7)fade*=smoothstep(.84,1.08,pos.y);
        if(i<7)d=sdRune(rot2(.4*sin(ph+b))*q/.178,b)*.178;
        c+=(i<7||j>.39?amber:ice)*fade*(.4+j)*(
            2.6*line(d,.005+j*.004)+.32*bell(d/.026)+.058*bell(d/.068));
    }
    return c;
}

void main(){
    vec2 res=max(uResolution,vec2(1));
    t=fract(uTime/3.); ph=TAU*t;
    openAmt=clamp(uOpen,0.,1.);
    charge=.5+.5*cos(ph-2.35);
    flash=bell((t-.387)/.059);
    px=(uCamMode==1?1.56:4.05)/min(res.y,res.x*.80);
    vec2 p=(gl_FragCoord.xy-.5*res)*px+(uCamMode==1?vec2(.48,.31):vec2(0,.98));
    vec3 c=stage(vec2(p.x,-p.y/.456));
    vec3 fx=stream(p,0.)+stream(p,1.)+sparks(p);
    // Rotating turbulent wake, drawn upward into the pulse.
    vec2 uv=vec2(p.x*3.,p.y*1.7);
    float roll=fbm2(uv+unit(ph));
    float smoke=fbm2(uv*2.+roll*3.+unit(-ph));
    float veil=bell((p.x+.55*(roll-.5))/(.24+.26*smoke))*bell((p.y-.76)/1.02)*smoothstep(-.08,.23,p.y);
    fx+=blue*(.12+charge)*veil*(.05+smoke*smoke*1.8);
    fx+=ice*veil*bell((smoke-.56)/.055)*(.04+.12*flash);
    float r=length(p*vec2(1,1.54));
    fx+=ice*(.22+charge+flash)*bell(r/.36);
    fx+=COL_CORE*(.36+flash*2.)*bell(r/.137);
    fx+=ice*flash*(line(p.x,.018)*1.4+.4*bell(p.x/.1))*bell((p.y-.55)/.96)*smoothstep(-.15,.08,p.y);
    fx+=COL_CORE*flash*bell(p.y/.016)*bell(p.x/.99);
    if(uLightMode==1)c=vec3(dot(c*.64+fx*.18,vec3(.299,.587,.114))+.019);
    else c+=fx;
    c=pow(acesToneMap(c*.82),vec3(1./2.2));
    fragColor=vec4(c,1.);
}
