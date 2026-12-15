#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-ceramics-lib-14-vitrifying-kiln-cone-bending
// Vitrifying kiln cone bending | Orton witness pack | guard 7, firing 6, guide 5
// Quilez smooth union and tetrahedral normals, see THIRD_PARTY_NOTICES.md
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

float hash13(vec3 p) {
    vec3 p3 = fract(p * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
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
        p = m * p * 2.02 + vec2(11.7, 23.1);
        a *= 0.5;
    }
    return s;
}

// Rounded box SDF (Inigo Quilez)
float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

// Exact 2D equilateral triangle SDF (Inigo Quilez)
float sdEqTriangle2D(vec2 p, float r) {
    const float k = 1.732050808;
    p.x = abs(p.x) - r;
    p.y = p.y + r / k;
    if (p.x + k * p.y > 0.0) p = vec2(p.x - k * p.y, -k * p.x - p.y) * 0.5;
    p.x -= clamp(p.x, -2.0 * r, 0.0);
    return -length(p) * sign(p.y);
}

float heat,fire;
const vec3 guardRoot=vec3(-.58,.18,.136),fireRoot=vec3(-.197,.18,.004),guideRoot=vec3(.186,.18,-.135);
const vec2 T=vec2(.1395431,.990216),N=vec2(.990216,-.1395431);
// In the tilted socket frame the fibre runs straight, turns through b,
// then continues on the last tangent under the weight of the softened nose.
vec4 cone(vec3 p,float b,float id){
    vec2 q=vec2(dot(p.xy,N),dot(p.xy,T)-.092);
    float R=.66/b;
    vec2 r=q-vec2(R,0);
    vec2 t=vec2(sin(b),cos(b));
    float s,x,cap;
    if(q.y<0. && dot(r,vec2(cos(.5*b),-sin(.5*b)))<0.){
        s=q.y+.092; x=q.x; cap=-s-.10;
    }else if(dot(r,t)>0.){
        s=.752+dot(r,t); x=R+dot(r,vec2(t.y,-t.x));cap=s-.94;
    }else{
        s=.092+R*atan(max(r.y,0.),-r.x+1e-8);x=R-length(r);cap=-.092;
    }
    float h=sat(s/.94), glass=smoothstep(.4,2.,b);
    float bevel=.007+.012*glass*smoothstep(.08,.75,h);
    float size=mix(.107,.005,h)+glass*.006*sin(PI*h);
    vec2 face=rot2(PI-.53)*vec2(x,p.z);
    float d=sdEqTriangle2D(face,size)-bevel;
    return vec4(smax(d,cap,.015),id,s,-face.x);
}
float socket(vec2 v){return exp(-dot(v,v)*68.);}
float clay(vec3 p){
    vec3 q=p-vec3(.104,.08,0);
    q.z+=q.x*.123;
    float hills=socket(p.xz-guardRoot.xz)+socket(p.xz-fireRoot.xz)+socket(p.xz-guideRoot.xz);
    float a=sin(10.*q.x+4.*q.z)*.009+.006*sin(q.z*19.-q.x*6.);
    float pad=1.-smoothstep(.06,.19,length(p.xz-vec2(.782,-.135)));
    q.y-=(.036*hills+a)*smoothstep(.03,.17,p.y)*(1.-pad);
    q.z+=.014*sin(q.x*9.+q.y*13.)+.008*sin(q.y*32.-q.x*5.);
    float grit=vnoise2(vec2(q.x+.41*q.z,q.y-.76*q.z)*27.);
    return sdRoundBox(q,vec3(.755,.025,.258),.075)+.005*(grit-.5)*(1.-pad)*smoothstep(.0,.046,p.y);
}
vec4 mapScene(vec3 p){
    vec4 h=cone(p-fireRoot,fire,1.);
    vec4 g=cone(p-guardRoot,.085+.12*heat,2.);
    vec4 l=cone(p-guideRoot,2.545,0.);
    if(g.x<h.x)h=g;
    if(l.x<h.x)h=l;
    if(p.y<.32+h.x){
        float d=clay(p);
        float weld=smin(h.x,d,.011);
        if(d<h.x)h=vec4(d,3,0,0);
        h.x=weld;
    }
    return h;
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

float calcShadow(vec3 ro, vec3 rd) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 42; i++) {
        float h = mapDist(ro + rd * t);
        if (h < 0.0004) return 0.0;
        res = min(res, 11.0 * h / t);
        t += max(h * 0.72, 0.013);
        if (t > 6.5) break;
    }
    return clamp(res, 0.0, 1.0);
}

vec3 getKeyDir(int lightMode, vec3 p) {
    if (lightMode == 2) {
        return safeNorm(vec3(3.4, 0.85, 0.65) - p * 0.12);
    } else if (lightMode == 3) {
        return safeNorm(vec3(-1.8, 1.55, -3.2) - p * 0.12);
    } else if (lightMode == 1) {
        return safeNorm(vec3(-2.0, 2.5, 2.2) - p * 0.12);
    }
    // Warm-neutral spyhole key light + kiln element glow from back-left
    return safeNorm(vec3(-1.8, 2.4, 2.4) - p * 0.12);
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

// Rounded tool impressions on the broad front face
float line(vec2 p,vec2 a,vec2 b){
    vec2 v=b-a;
    return length(p-a-v*sat(dot(p-a,v)/dot(v,v)));
}
float mark(vec2 v,float id){
    float d=line(v,vec2(-.019,.034),vec2(.018,.034));
    if(id>1.5)return min(d,line(v,vec2(.018,.034),vec2(-.012,-.034)));
    float ring=abs(length(v-vec2(0,-.015))-.019);
    if(id>.5)return min(ring,min(line(v,vec2(-.019,-.015),vec2(-.019,.013)),
        min(abs(length(v-vec2(0,.013))-.019)+max(.013-v.y,0.),line(v,vec2(-.019,.013),vec2(-.013,.027)))));
    return min(d,min(line(v,vec2(-.019,.034),vec2(-.019,.003)),min(line(v,vec2(-.019,.003),vec2(0,.004)),ring+max(-v.x-.001,0.)*smoothstep(-.029,-.017,v.y))));
}
vec3 chamber(vec3 rd){
    vec2 uv=rd.xy/(-rd.z);
    float y=uv.y-.033*uv.x+.01*sin(uv.x*6.);
    float v=fbm2(uv*8.);
    float dy=y+.064+.009*v;
    float coils=cos(uv.x*93.+v*7.);
    vec3 wall=vec3(.063,.031,.036)*(.29+v);
    wall+=vec3(.29,.045,.008)*exp(-abs(dy)*13.)*(.52+v);
    wall+=vec3(1.34,.282,.027)*exp(-sq(dy/.025))*(.71+.12*coils)*smoothstep(-.35,.4,uv.x);
    wall*=.19+.16*heat;
    return uLightMode==1?vec3(.082+.03*v):wall;
}
vec3 shade(vec3 p,vec3 n,vec3 rd,vec4 hit){
    float id=hit.y;
    vec3 k=getKeyDir(uLightMode,p);
    vec3 rim=normalize(vec3(.56,.6,-1.));
    float sh=calcShadow(p+n*.004,k);
    float ao=1.;
    for(int i=1;i<=4;i++){
        float l=.012*float(i*i);
        vec3 a=p+n*l;
        ao-=.2*sat(1.-min(a.y,mapDist(a))/l);
    }
    vec2 uv=p.xz;
    if(id==3.)uv=vec2(p.x+.37*p.z,p.y-.73*p.z+.12*p.x);
    if(id<3.)uv=hit.wz+vec2(id*1.35,0.);
    float mott=fbm2(uv*15.);
    float grain=.68*vnoise2(uv*238.)+.32*vnoise2(uv*456.)-.5;
    vec2 chip=rot2(.62)*uv*169.+vec2(mott,vnoise2(uv*92.))*1.3;
    float sand=vnoise2(chip+4.);
    float pit=smoothstep(.745,.965,sand+.17*grain);
    vec3 bump=vec3(grain,vnoise2(uv*173.)-.5,vnoise2(uv*125.)-.5);
    float glass=0.,hot=0.;
    vec3 al;
    if(id<3.){
        float s=hit.z;
        float front=id<.5?.17:(id<1.5?.55-.34*heat:1.);
        glass=smoothstep(front-.09,front+.17,s+.125*(mott-.5));
        hot=smoothstep(.095,.94,s)*(.18+.82*glass)*(.65+.35*heat);
        al=id>1.5?vec3(.72,.58,.4):(id>.5?vec3(.53,.276,.115):vec3(.36,.157,.076));
        al=mix(al,vec3(.20,.044,.012),glass);
        vec2 label=vec2(hit.w,hit.z-.171);
        float d=mark(label,id)+.00075*grain;
        float rootZ=id>1.5?guardRoot.z:(id>.5?fireRoot.z:guideRoot.z);
        float ink=(1.-smoothstep(.003,.007,d))*smoothstep(.01,.028,p.z-rootZ);
        al*=1.-.55*ink;
        bump.y+=(mark(label+vec2(0,.002),id)-d)*1900.*ink;
        bump.x+=(mark(label+vec2(.002,0),id)-d)*1900.*ink;
        bump*=mix(.132,.026,glass);
        al*=.8+.4*mott+(.25*grain-.46*pit)*(1.-.82*glass);
    }else{
        al=id==3.?vec3(.256,.132,.066):vec3(.063,.047,.046);
        al*=.36+1.16*mott+.45*grain+.23*sand;
        al*=1.-.7*pit;
        al+=vec3(.115,.083,.056)*smoothstep(.8,.99,vnoise2(uv*104.)+.18*grain);
        bump*=id==3.?.48:.28;
    }
    vec3 m=normalize(n+bump-n*dot(bump,n));
    vec3 r=reflect(rd,m);
    float edge=pow(sat(1.+dot(rd,m)),3.);
    vec3 light=vec3(.22,.139,.118)*(.75+.35*m.y)+vec3(.97,.82,.71)*sh*sat(dot(m,k));
    light+=vec3(2.1,.52,.082)*sat(dot(m,rim))*(.6+.4*heat);
    vec3 c=al*light*ao*ao;
    if(id<3.)c*=.38+.62*smoothstep(.0,.044,clay(p));
    if(id==3.){
        float seat=min(length(p.xz-guardRoot.xz),min(length(p.xz-fireRoot.xz),length(p.xz-guideRoot.xz)));
        c*=.43+.57*smoothstep(.06,.158,seat);
    }
    float strip=exp(-sq((r.y-.27)/.11))*smoothstep(-.3,.45,-r.z);
    float port=exp(29.*(dot(k,r)-1.));
    c+=(.038+.48*glass)*ao*(vec3(1.,.85,.73)*port*sh+vec3(1.,.42,.12)*strip+edge*vec3(.45,.22,.1));
    if(uLightMode!=1){
        float skin=.68+.49*mott+.14*grain-.18*pit;
        float transmission=.55+.45*sat(dot(m,rim)+.48)+.42*edge;
        c+=(vec3(2.23,.43,.026)*hot*hot*hot+vec3(.25,.026,.004)*glass*hot)*skin*transmission;
        float kilnSlit=exp(-sq((r.x-.69+.07*mott)/.09))*smoothstep(.24,.54,r.z);
        c+=kilnSlit*glass*vec3(.36,.156,.059);
        float window=exp(-sq((r.x+.795)/.085))*smoothstep(.35,.85,r.z);
        float roof=exp(-sq((r.y-.56)/.075))*smoothstep(.2,.54,r.z);
        c+=glass*(vec3(.35,.24,.16)*window+vec3(.64,.31,.12)*roof)*(.4+.6*sh);
        float foot=length(p-vec3(.77,.18,-.135));
        c+=vec3(.64,.113,.005)*exp(-foot*17.)*(.55+.45*heat);
        c+=vec3(.24,.041,.007)*ao*(.42+heat)*smoothstep(.18,.85,-p.z);
    }
    return c;
}
vec3 sampleKiln(vec2 offset){
    vec3 target=vec3(.08,.51,0.);
    vec3 eye=vec3(.59,1.32,3.65);
    float focal=5.02;
    if(uCamMode==1){eye=vec3(.54,.97,1.87);target=vec3(.17-.14*(1.-heat),.606+.24*(1.-heat),0.);focal=4.82;}
    vec3 f=normalize(target-eye), rt=normalize(cross(f,vec3(0,1,0)));
    vec2 uv=(2.*(gl_FragCoord.xy+offset)-uResolution)/min(uResolution.y,.75*uResolution.x);
    vec3 rd=normalize(f*focal+rt*uv.x+cross(rt,f)*uv.y);
    float floorT=eye.y/max(.001,-rd.y);
    float t=(-eye.z+.62)/rd.z, endT=min(floorT,(-eye.z-.54)/rd.z);
    for(int i=0;i<182;i++){
        if(t>endT)break;
        vec3 p=eye+t*rd;
        vec4 h=mapScene(p);
        if(h.x<.00032)return shade(p,calcNormal(p),rd,h);
        t+=h.x*.72;
    }
    vec3 back=chamber(rd);
    vec3 g=eye+floorT*rd;
    if(g.z< -1.08)return back;
    vec3 floorCol=shade(g,vec3(0,1,0),rd,vec4(0,4,0,0));
    return mix(floorCol,back,smoothstep(.85,1.08,-g.z));
}
void main(){
    heat=.5-.5*cos(TAU*(fract(uTime/3.)-.055));
    heat+=.32*sat(uOpen)*(1.-heat);
    fire=.245+1.205*heat;
    vec3 c=.5*(sampleKiln(vec2(-.24,.19))+sampleKiln(vec2(.24,-.19)));
    if(uLightMode==1)c=vec3(dot(c,vec3(.3,.59,.11)));
    fragColor=vec4(pow(acesToneMap(c*.85),vec3(1./2.2)),1.);
}
