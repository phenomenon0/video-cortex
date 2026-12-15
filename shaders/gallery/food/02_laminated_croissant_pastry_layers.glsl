#version 300 es
// Laminated croissant pastry layers | food/02
// Original study and notices: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-food-lib-02-laminated-croissant-pastry-layers
// David Hoskins hashes, Inigo Quilez distance blends and tetrahedral normal,
// Krzysztof Narkowicz filmic curve. See THIRD_PARTY_NOTICES.md.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
const float PI  = 3.14159265359;
const float TAU = 6.28318530718;
float smin(float a,float b,float k){
    float h = clamp(0.5 + 0.5 * (b - a) / max(k, 1e-5), 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// --- Procedural hashes & noise ---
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

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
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

float noise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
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
    float nxy0 = mix(nx00, nx10, u.y);
    float nxy1 = mix(nx01, nx11, u.y);
    return mix(nxy0, nxy1, u.z);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * noise2(p);
        p = m * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

// Fast Voronoi returning vec2(f1, f2 - f1) for honeycomb alveoli walls
vec2 voronoiAlveoli(vec2 x) {
    vec2 n = floor(x);
    vec2 f = fract(x);
    float md1 = 8.0;
    float md2 = 8.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 o = hash22(n + g);
            vec2 r = g + (0.14 + 0.72 * o) - f;
            float d = dot(r, r);
            if (d < md1) {
                md2 = md1;
                md1 = d;
            } else if (d < md2) {
                md2 = d;
            }
        }
    }
    float d1 = sqrt(md1);
    float d2 = sqrt(md2);
    return vec2(d1, d2 - d1);
}
float sat(float a){return clamp(a,0.,1.);}
float sq(float a){return a*a;}
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
mat2 A,B;
vec2 ca,cb;
vec3 local(vec3 p,float side){
    p.xz=side<0.?A*(p.xz-ca):B*(p.xz-cb);
    return p;
}
// Envelope of a rolled triangle. The pointed end sinks onto the tray.
vec3 profile(vec3 q){
    float x=clamp(q.x,0.,1.16);
    float t=1.-.89*pow(x/1.16,1.63);
    vec2 section=vec2(q.z-.22*x*x,q.y-.304*t);
    float angle=atan(section.x,section.y+1e-7);
    float w=x*(2.55+.96*x)+.39-.31*angle*smoothstep(-1.,-.86,cos(angle))+.17*sin(4.*x+angle)
            +.135*(noise3(q*8.)-.5);
    float f=fract(w);
    float lip=smoothstep(.01,.53,f)-smoothstep(.78,1.,f);
    float fringe=noise2(vec2(w*26.,section.y*17.+section.x*11.));
    lip+=(fringe-.5)*.15*smoothstep(.42,.9,f);
    lip=mix(.43,lip,smoothstep(.0,.245,q.y));
    float radius=t*(.386+.081*lip+.036*(noise3(q*9.+11.)-.5)+.013*(noise3(q*30.)-.5));
    float d=length(vec3(section*vec2(.94,1.07),max(0.,q.x-x)))-radius;
    return vec3(d,w,lip);
}
float shell(vec3 q){
    return smax(profile(q).x,-q.x,.006);
}
float scene(vec3 p){
    return min(shell(local(p,-1.)),shell(local(p,1.)));
}
// Twist the gluten network as a whole. Gas cells elongate along the roll.
float dough(vec3 q,float side){
    vec2 u=vec2(q.z,q.y-.283)*vec2(2.07,2.50);
    u+=.166*(vec2(noise2(u*3.),noise2(u*3.+19.))-.5);
    float r=length(u);
    vec2 v=turn(-1.46*r)*u+q.x*vec2(1.2,1.)*side;
    vec2 cell=voronoiAlveoli(v*4.15+6.);
    float aperture=min(cell.y-.105,.715-cell.x);
    float edge=min(-profile(vec3(0.,q.yz)).x,q.y);
    float collar=(edge-.039)*2.9;
    vec2 small=voronoiAlveoli(v*12.5+3.);
    float pore=min(.56-small.x,small.y-.154);
    aperture=smin(aperture,collar*3.,.18);
    aperture=max(aperture,.35*pore*smoothstep(.0,.095,.13-edge)+min(0.,pore)*.24-.018);
    float hole=min(aperture,(edge-.017)*9.)+.075*(noise3(q*95.)-.5)+.029*(noise3(q*236.)-.5);
    return smax(-q.x,.050*hole-4.*sq(q.x),.004);
}
vec3 gradient(vec3 q,float side,bool inside){
    vec3 g=vec3(0);
    for(int i=0;i<4;i++){
        vec3 k=vec3(i<2?1.:-1.,i%2==0?1.:-1.,i==0||i==3?1.:-1.);
        vec3 v=q+k*.00082;
        g+=k*(inside?dough(v,side):shell(v));
    }
    g=normalize(g+vec3(.00000001));
    g.xz=side<0.?transpose(A)*g.xz:transpose(B)*g.xz;
    return g;
}
float shade(vec3 p,vec3 l){
    float a=1.,t=.018;
    for(int i=0;i<32;i++){
        float d=scene(p+t*l);
        a=min(a,3.7*d/t);
        if(a<.001||t>2.)break;
        t+=max(.013,.68*d);
    }
    return smoothstep(-.08,1.,a);
}
vec3 bench(vec3 p,vec3 light){
    vec2 u=p.xz;
    if(length(u)>6.)return vec3(.006,.008,.01);
    float n=fbm2(u*4.)+.3*fbm2(u*49.)+.18*noise2(277.*u);
    vec3 c=vec3(.058,.069,.076)*(.45+.73*n);
    float ao=smoothstep(-.08,.39,scene(p+vec3(0,.13,0)));
    float contact=smoothstep(.0,.066,scene(p+vec3(0,.029,0)));
    float s=shade(p,light);
    c*= (.23+.84*s)*(.14+.86*ao)*(.42+.58*contact)*(.32+.68*exp(-.31*dot(u,u)));
    // Angular fragments split off the baked edges on the cutting surface.
    for(int i=0;i<2;i++){
        float scale=i==0?7.:17.;
        vec2 v=u*scale+float(i)*4.8;
        vec2 id=floor(v);
        vec2 seed=hash22(id);
        vec2 center=(id+.27+.46*seed-float(i)*4.8)/scale;
        float area=length((center-vec2(.01,.53))*vec2(.65,1.));
        if(hash12(id+43.7)>.34*exp(-5.4*area*area) || area>.85)continue;
        vec2 r=turn(seed.x*23.)*(fract(v)-.27-.46*seed);
        float size=.031+.141*seed.y*seed.y;
        float flake=max(abs(r.x)*.89+.52*abs(r.y),abs(r.y+.24*r.x)*1.43+.34*r.x)+.071*(noise2(u*180.)-.5);
        c*=.23+.77*smoothstep(size*.78,size*1.62,flake-.44*r.y);
        c=mix(c,mix(vec3(.36,.074,.009),vec3(.98,.52,.135),noise2(u*108.))*(.16+.68*s)*(.15+.85*ao)*contact*(.77+.29*r.x/size),1.-smoothstep(size-.01,size+.012,flake));
    }
    return mix(c,vec3(.006,.008,.01),smoothstep(2.,5.9,length(u)));
}
vec3 render(vec2 uv){
    float phase=TAU*fract(uTime/3.);
    float yaw=.19*sin(phase),elev=.43+.10*cos(phase);
    bool closeup=uCamMode==1;
    vec3 target=vec3(-.04,.28,-.065);
    float width=3.17+.36*sat(uOpen);
    if(closeup){yaw-=.47;elev=.13+.07*cos(phase);target=vec3(cb.x,.324,cb.y);width=1.26;}
    vec3 eye=vec3(sin(yaw)*cos(elev),sin(elev),cos(yaw)*cos(elev));
    vec3 right=vec3(cos(yaw),0.,-sin(yaw));
    vec3 ro=target+eye*5.;
    vec3 rd=normalize(-eye*5.+width*(uv.x*right+uv.y*cross(eye,right)));
    vec3 l=normalize(vec3(-.76,1.,.47));
    if(uLightMode==2)l=normalize(vec3(-1.,.26,.24));
    if(uLightMode==3)l=normalize(vec3(.24,.68,-1.));
    float floorT=ro.y/max(.001,-rd.y);
    float t=3.,d=1.;
    for(int i=0;i<150;i++){
        vec3 p=ro+t*rd;
        d=scene(p);
        if(d<.00034||t>min(7.,floorT))break;
        t+=.47*d;
    }
    if(t>=floorT||d>.0004)return bench(ro+rd*floorT,l);
    vec3 p=ro+t*rd;
    float side=shell(local(p,-1.))<shell(local(p,1.))?-1.:1.;
    vec3 q=local(p,side);
    bool cut=q.x<.0005&&profile(q).x<-.001;
    if(cut){
        vec3 ray=local(p+rd,side)-q;
        for(int i=0;i<60;i++){
            float h=dough(q,side);
            if(h<.00018)break;
            q+=ray*.48*h;
        }
    }
    vec3 n=gradient(q,side,cut);
    float shadow=shade(p+.011*n,l);
    float grain=noise3(q*166.)-.5;
    float crack=noise3(q*51.)-.5;
    vec3 albedo;
    float ao=1.,coat=0.;
    if(cut){
        float edge=min(-profile(vec3(0.,q.yz)).x,q.y);
        float rim=1.-smoothstep(.002,.026,edge);
        float fold=noise2(vec2(edge*190.+crack*.62,q.z*9.+q.y*7.));
        float air=max(0.,q.x);
        albedo=mix(vec3(1.,.745,.39),vec3(.48,.143,.026),rim);
        ao=(.07+.93*exp(-air*49.))*mix(.46+.74*fold,1.,smoothstep(.012,.058,edge));
        ao*=.76+.33*noise3(q*351.);
        albedo*=vec3(1.,.73+.27*ao,.53+.47*ao);
    }else{
        vec3 h=profile(q);
        float band=h.y+.06*crack+.018*grain;
        float leaf=noise2(vec2(band*21.,(q.y+q.z)*9.));
        float split=smoothstep(.45,.91,fract(h.y))+.55*(1.-h.z);
        float exposed=smoothstep(.34,.83,split);
        float ribbon=noise2(vec2(h.y*51.+.83*crack,(q.y+q.z)*21.));
        float bake=sat(.08+.57*h.z+.21*q.y+.17*q.x+.46*crack+.47*(leaf-.5)-.24*split);
        albedo=mix(vec3(1.,.62,.224),vec3(.585,.154,.019),smoothstep(.04,.61,bake));
        albedo=mix(albedo,vec3(.166,.028,.005),smoothstep(.57,1.,bake));
        float peel=noise2(vec2(h.y*36.+.73*crack,q.y*7.-q.z*10.));
        float fissure=smoothstep(.52,.82,peel)*exposed;
        albedo=mix(albedo,vec3(.95,.49,.158),.65*fissure);
        ao=(.47+.53*h.z)*(1.+split*(ribbon-.60)*1.12)*(1.-.62*exposed*smoothstep(.61,.86,1.-peel));
        albedo*=.72+.51*leaf;
        coat=.63*h.z*(.58+grain)*(1.-.75*exposed);
        n=normalize(n+.58*vec3(leaf-.5+split*(ribbon-.5),crack,grain));
    }
    ao*=.31+.69*smoothstep(0.,.128,p.y);
    vec3 rimLight=normalize(vec3(.43,.6,-1.));
    float key=sat(.19+.85*dot(n,l))*shadow;
    float rim=sat(dot(n,rimLight));
    vec3 light=vec3(.22,.182,.152)+1.12*key+vec3(.33,.36,.4)*rim+.125*n.y;
    float spec=pow(sat(dot(n,normalize(l-rd))),48.)*shadow+
             1.45*pow(sat(dot(n,normalize(rimLight-rd))),43.);
    return ao*(light*albedo*(1.+.43*grain+.36*crack)+coat*spec);
}
void main(){
    float op=sat(uOpen);
    ca=vec2(-.29-.15*op,-.20);cb=vec2(.50+.15*op,.29);
    A=turn(.42+.11*op)*mat2(-1.,0.,0.,1.);
    B=turn(1.10+.09*op);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/max(uResolution.x,1.);
    vec2 stepUV=vec2(.23,.19)/max(uResolution.x,1.);
    vec3 c=max(.5*(render(uv+stepUV)+render(uv-stepUV)),vec3(.0016));
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
