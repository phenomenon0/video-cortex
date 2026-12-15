#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ============================================================================
// Constants & Helpers
// ============================================================================
const float PI = 3.14159265359;
const float TAU = 6.28318530718;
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

float noise2D(vec2 p) {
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
    mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * noise2D(p);
        p = rot * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}
vec2 raySegmentDist(vec3 ro, vec3 rd, vec3 a, vec3 b) {
    vec3 u = rd;
    vec3 v = b - a;
    vec3 w = ro - a;
    float aDot = dot(u, u); // 1.0
    float bDot = dot(u, v);
    float cDot = dot(v, v);
    float dDot = dot(u, w);
    float eDot = dot(v, w);
    float denom = aDot * cDot - bDot * bDot;

    float sc, tc;
    if (denom < 1e-6) {
        sc = 0.0;
        tc = (bDot > cDot ? dDot / bDot : eDot / (cDot + 1e-6));
    } else {
        sc = (bDot * eDot - cDot * dDot) / denom;
        tc = (aDot * eDot - bDot * dDot) / denom;
    }
    tc = clamp(tc, 0.0, 1.0);
    sc = max(0.0, dot(a + v * tc - ro, u));
    vec3 pRay = ro + u * sc;
    vec3 pSeg = a + v * tc;
    return vec2(length(pRay - pSeg), sc);
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
// thermal/lib/09_welding_arc_and_molten_slag_pool.glsl
// Original study credits in credit.md and THIRD_PARTY_NOTICES.md:
// David Hoskins hashes, Inigo Quilez SDF blends and normals, K. Narkowicz ACES.
float phase,A,startX,powerArc;
vec3 tip,axis,root;
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
float across(vec3 p){return .7071*(p.z-p.y);}
float radius(vec3 p){return length(vec2(p.x,across(p)));}
float weld(vec3 p){
    float v=across(p),r=radius(p);
    float dx=p.x-clamp(p.x,startX,.05);
    // A gently convex throat, with longer legs on the adjoining plates.
    float d=length(vec3(p.yz+.27,dx*1.12)) - 1.35;
    if(d>.31)return d-.18;
    float flow=noise2D(vec2(p.x*2.,v*3.));
    float u=p.x-.45*v*v+.13*flow+.092*sin(2.7*p.x);
    float scale=smoothstep(.95,1.8,r);
    float ripple=sin(17.*u)+.42*sin(31.*u+.8);
    d-=.081*(flow-.5)+.023*ripple*scale+.024*(noise2D(p.xz*13.)-.5)*scale;
    d+=.13*exp(-10.*r*r)-.058*exp(-9.*sq(r-.56-.13*(flow-.5)));
    d+=.014*sin(15.*r-4.*A+4.*flow)*(1.-scale);
    return d;
}
float rod(vec3 p){
    vec3 q=p-tip;
    float h=dot(q,axis),r=length(q-h*axis);
    float core=length(vec2(r,min(h-.123,0.)))-.123;
    float edge=.16+.036*sin(24.*q.x+11.*q.z)+.018*sin(41.*q.z);
    return min(core,smax(r-.239+.037*(1.-smoothstep(.15,.42,h)),edge-h,.055));
}
float upper(vec3 p){
    return smax(smax(-p.y,p.y-1.48,.018),p.z,.10);
}
float scene(vec3 p){
    return min(rod(p),smin(min(p.y,upper(p)),weld(p),.105));
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    float e=.002;
    return normalize(k.xyy*scene(p+e*k.xyy)+k.yyx*scene(p+e*k.yyx)+
                     k.yxy*scene(p+e*k.yxy)+k.xxx*scene(p+e*k.xxx));
}
vec3 heat(float t){
    t=max(0.,t);
    return vec3(3.9*pow(t,3.),.76*pow(t,5.),.058*pow(t,7.));
}
vec3 shade(vec3 p,vec3 eye){
    vec3 n=normalAt(p);
    float v=across(p),r=radius(p);
    bool electrode=rod(p)<.003;
    float bead=1.-smoothstep(.002,.069,weld(p));
    float h=dot(p-tip,axis);
    vec2 uv=vec2(p.x,p.z-p.y);
    if(electrode)uv=vec2(p.x-.46*h,h);
    float grain=fbm2(uv*7.);
    float brush=noise2D(uv*vec2(2,69));
    float grit=noise2D(uv*81.);
    float scuff=noise2D(vec2(uv.x*.98+uv.y*.76,uv.y*73.-uv.x*11.));
    float scale=fbm2(uv*3.7+grain);
    float tarnish=fbm2(uv*1.3);
    float band=length(vec2(p.x-clamp(p.x,startX,0.),uv.y))+.51*(tarnish-.5)+.21*(grain-.5);
    vec3 steel=vec3(.38,.46,.56)*(.11+.61*tarnish+.15*grain+.24*brush+.31*scale+.11*scuff);
    vec3 tint=mix(vec3(.24,.16,.13),vec3(.19,.23,.47),smoothstep(1.14,1.6,band));
    tint=mix(tint,vec3(.54,.33,.16),smoothstep(1.68,2.23,band));
    steel=mix(tint*.73,steel,smoothstep(1.77,2.52,band));
    steel*=.67+.45*scale+.21*smoothstep(.76,.94,scuff);
    // Small cooled spatter caps with a dark fusion line, on the horizontal plate.
    vec2 cell=floor(p.xz*2.3);
    vec2 center=.21+.58*vec2(hash12(cell+4.),hash12(cell+8.));
    vec2 offset=fract(p.xz*2.3)-center;
    float size=.022+.129*pow(hash12(cell+13.),4.);
    float rho=length(offset)/size;
    if(p.y<.003 && p.z>1.22 && hash12(cell)<.39){
        steel*=1.-.49*exp(-sq((rho-1.)/.32));
        steel+=vec3(.36,.4,.46)*(1.-smoothstep(.48,.95,rho));
        n=normalize(mix(n,normalize(vec3(offset.x,.38*size,offset.y)),1.-smoothstep(.76,1.12,rho)));
    }
    vec3 emit=vec3(0);
    float rough=.38+.29*grain;
    if(bead>0.){
        vec2 q=vec2(p.x,v);
        float liquid=1.-smoothstep(.64,1.94,r);
        float eddy=fbm2(q*3.+.33*liquid*vec2(cos(A*2.+r*4.),sin(A*2.+r*4.)));
        float crust=fbm2(q*vec2(4.,6.)+eddy*1.39+.16*liquid*vec2(cos(A),sin(A)));
        float slag=smoothstep(.38,.56,crust+.12*grain-.07)*smoothstep(.34,1.25,r);
        float t=1.21*exp(-.413*r-.67*v*v-.42*max(p.x,0.))+.23*(eddy-.5);
        t*=1.-.65*slag;
        emit=heat(t)*bead;
        steel=mix(steel,mix(vec3(.32,.33,.36),vec3(.17,.165,.16),slag),bead);
        rough=mix(rough,.22+.19*slag,bead);
    }
    if(electrode){
        float burn=h+.095*(grain-.5)+.035*(grit-.5);
        steel=mix(vec3(.063,.044,.038),vec3(.63,.58,.49),smoothstep(.22,.65,burn))*(.12+1.25*grain+.5*grit);
        rough=.87;
        emit=heat(1.31*exp(-max(0.,burn)*4.8));
    }
    float ao=1.;
    for(int i=1;i<=4;i++){
        float l=.061*float(i*i);
        ao*=.64+.36*sat(scene(p+n*l)/l);
    }
    vec3 slope=vec3(grit-.5,grain-.5,brush-.5);
    n=normalize(n+slope*(electrode?.21:mix(.068,.024,bead)));
    vec3 R=reflect(-eye,n);
    vec3 key=normalize(uLightMode==2?vec3(-1,.12,.1):uLightMode==3?vec3(.45,.41,-1.):vec3(.76,.85,.18));
    float env=.022+.10*max(dot(n,key),0.)+.21*exp(-sq((R.x-.43)/.16)-sq((R.y-.61)/.25));
    env+=.38*exp(-sq((R.z+.31)/.12)-sq((R.y-.78)/.35));
    if(uLightMode==1)return vec3(ao*(.055+.22*sat(dot(key,n))+.22*env+.13*sat(dot(n,normalize(vec3(-1.,.3,.8))))));
    if(uLightMode==2)env+=.54*sat(dot(n,key))*sat(1.-.25*abs(p.x));
    if(uLightMode==3)env=.44*env+.5*sat(dot(n,key))+.28*pow(1.-sat(dot(eye,n)),3.);
    vec3 light=mix(root,tip,.62)-p;
    float d=length(light);
    vec3 L=light/max(.001,d);
    float att=powerArc/(.42+d*d);
    float spec=exp((sat(dot(R,L))-1.)*18./rough);
    vec3 blue=vec3(.24,.59,1.38)*att*(.7*sat(dot(n,L))+2.4*spec);
    vec3 warm=vec3(.82,.148,.019)*max(0.,dot(n,normalize(vec3(-.96,.86,.92)-p)))/(.45+dot(p-vec3(-.96,.86,.92),p-vec3(-.96,.86,.92)));
    return emit+steel*ao*(env+blue+warm)*(.87+.26*grit);
}
vec3 discharge(vec3 o,vec3 ray,float hit){
    vec3 c=vec3(0);
    for(int i=0;i<10;i++){
        float f=(float(i)+.5)*.1;
        vec3 b=mix(root,tip,f);
        b.xz+=.053*sin(PI*f)*sin(vec2(7.*A,9.*A)+f*5.);
        float t=dot(b-o,ray);
        float d=length(o+ray*t-b);
        float w=.055+.081*sq(1.-f);
        c+=smoothstep(-w,w,hit-t)*(vec3(1.51,3.9,6.2)*exp(-sq(d/w))+vec3(.008,.053,.25)*exp(-4.8*d));
    }
    c*=powerArc;
    for(int i=0;i<46;i++){
        float k=float(i)+4.;
        float rate=1.+step(.34,hash11(k+91.));
        float age=fract(phase*rate+hash11(k))*2./rate;
        float t=age*.72;
        vec3 V=vec3(16.*hash11(k+61.)-8.,2.+7.*hash11(k+201.),.5+6.*hash11(k+80.));
        vec3 b=vec3(.083*sin(3.*(A-TAU*age*.5)),.74,.74)+V*t-vec3(0,12.*t*t,0);
        vec3 a=b-(V-vec3(0,24.*t,0))*(.012+.034*hash11(k+42.));
        vec2 dst=raySegmentDist(o,ray,a,b);
        float s=.005+.008*hash11(k+13.);
        float tail=sat(dot(o+dst.y*ray-a,b-a)/max(.00001,dot(b-a,b-a)));
        s*=.63+.61*tail;
        float vis=smoothstep(0.,.06,age)*(1.-smoothstep(.49,1.,age))*smoothstep(0.,.12,b.y)*smoothstep(-.02,.02,hit-dst.y);
        c+=vis*(.13+.87*tail)*(vec3(5.,1.65,.28)*exp(-sq(dst.x/s))+vec3(.34,.066,.007)*exp(-dst.x*20.));
    }
    return c;
}
void main(){
    phase=fract(uTime/3.);
    A=phase*TAU;
    startX=-3.51-10.6*sat(uOpen);
    powerArc=1.+.13*sin(A*8.)+.08*cos(A*13.);
    root=vec3(.083*sin(3.*A),.55,.55);
    axis=normalize(vec3(.42,.88,.33));
    tip=root+vec3(0,.08,.08)+axis*(.99+.082*sin(4.*A));
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    bool macro=uCamMode==1;
    vec3 target=macro?vec3(-.32,.95,.73):vec3(-1.01+.42*sat(uOpen),1.09,.73);
    vec3 o=target+(macro?vec3(-1.65,3.,6.):vec3(-4.8,5.1,14.4));
    vec3 f=normalize(target-o),x=normalize(cross(f,vec3(0,1,0)));
    vec3 ray=normalize(f*2.46+x*uv.x+cross(x,f)*uv.y);
    float t=0.;
    for(int i=0;i<145;i++){
        float d=scene(o+ray*t);
        if(d<.00055)break;
        t+=d*.63;
    }
    vec3 col=shade(o+ray*t,-ray);
    if(uLightMode!=1){
        // Thin sheets of rising flux fume, attenuated by the solid hit.
        float along=dot(root-o,ray);
        for(int i=0;i<5;i++){
            float z=float(i)-2.;
            vec3 p=o+ray*(along+z*.46)-root;
            float y=p.y;
            vec2 q=vec2(p.x+.38*y,y)+z*3.74;
            vec2 drift=vec2(cos(A),sin(A));
            float curl=fbm2(q*1.28+.48*drift);
            // Two staggered plumes crossfade while rising, resetting at zero weight.
            float rise=fract(phase*2.+.13*z);
            vec2 field=q*2.2+curl*3.6+.19*drift;
            float a=mix(fbm2(field-vec2(0,3.2*rise)),fbm2(field-vec2(0,3.2*fract(rise+.5))),
                        .5+.5*cos(TAU*rise));
            float density=smoothstep(.42,.78,a)*exp(-sq((p.x+.43*y+curl-.5)/(.56+.48*max(y,0.))))*
                smoothstep(.08,.76,y)*smoothstep(-.12,.12,t-along-z*.46)*exp(-.63*max(y,0.));
            col=mix(col,vec3(.19,.39,.71)*powerArc,1.-exp(-.48*density));
        }
        col+=discharge(o,ray,t);
    }
    col=acesToneMap(col*max(.45,1.-.62*dot(uv,uv)));
    fragColor=vec4(pow(.0019+.938*col,vec3(1./2.2)),1);
}
