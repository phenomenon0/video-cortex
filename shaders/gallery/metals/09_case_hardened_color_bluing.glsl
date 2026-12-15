#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI = 3.14159265359;
const float INV_PI = 0.31830988618;

// -----------------------------------------------------------------------------
// Hash & 3D Value / Gradient Noise
// -----------------------------------------------------------------------------
float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

float noise3D(vec3 p) {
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

float fbm3D(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    const mat3 m = mat3(
        0.00,  0.80,  0.60,
       -0.80,  0.36, -0.48,
       -0.60, -0.48,  0.64
    );
    for (int i = 0; i < 5; i++) {
        v += a * noise3D(p);
        p = m * p * 2.03 + vec3(13.7, 29.1, 7.3);
        a *= 0.5;
    }
    return v;
}

float fbm3DLow(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    const mat3 m = mat3(
        0.00,  0.80,  0.60,
       -0.80,  0.36, -0.48,
       -0.60, -0.48,  0.64
    );
    for (int i = 0; i < 3; i++) {
        v += a * noise3D(p);
        p = m * p * 2.05 + vec3(5.2, 11.4, 3.8);
        a *= 0.5;
    }
    return v;
}

// -----------------------------------------------------------------------------
// SDF Primitives & Smooth Operations
// -----------------------------------------------------------------------------
float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// Case-hardened color bluing | stepped metallurgical sample
// David Hoskins hash, Inigo Quilez distance blends and tetrahedral normals,
// Krzysztof Narkowicz filmic fit. See THIRD_PARTY_NOTICES.md and
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-metals-lib-09-case-hardened-color-bluing
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
float outline(vec2 p, vec2 size,float r){
    vec2 q=abs(p)-size+r;
    return length(max(q,0.))+min(max(q.x,q.y),0.)-r;
}
float well(vec3 p){return length(vec2(p.x+.625,abs(p.z)-.21));}
float rim(vec3 p){return outline(p.xz-vec2(.265,0),vec2(.516,.371),.087);}
float shape(vec3 p){
    float edge=outline(p.xz,vec2(.9,.49),.105);
    float y=p.y-.32;
    float base=max(max(edge,-p.y),(.013+edge-p.y)*.707107);
    float stepEdge=outline(p.xz+vec2(.625,0),vec2(.275,.49),.105);
    float raised=smax(max(stepEdge,y-.123),(.043+stepEdge+y-.123)*.707107,.008);
    float slab=smax(max(y,base),(.036+edge+y)*.707107,.008);
    float d=max(base,smin(slab,raised,.031));
    // Concentric shallow turned samples, integral with the top.
    float w=well(p)-.133;
    float dish=smax((w-y+.123)*.707107,.073-y,.009);
    d=smax(d,-dish,.005);
    float line=length(vec2(rim(p),.0015));
    d=smax(d,(.007-line+y)*.707107,.003);
    float recess=outline(p.xy-vec2(.12,.16),vec2(.582,.086),.062);
    return smax(d,-max((recess+.49-abs(p.z))*.707107,.469-abs(p.z)),.006);
}
vec3 normalAt(vec3 p){
    vec2 e=vec2(1,-1);
    float h=.00038;
    return normalize(e.xyy*shape(p+e.xyy*h)+e.yyx*shape(p+e.yyx*h)
                    +e.yxy*shape(p+e.yxy*h)+e.xxx*shape(p+e.xxx*h));
}
// A single oxide order. The interrupted blue fringe borders thinner brown patches.
vec3 oxide(float t){
    vec3 c=mix(vec3(.42,.42,.38),vec3(.54,.312,.102),smoothstep(.12,.33,t));
    c=mix(c,vec3(.256,.083,.029),smoothstep(.32,.43,t));
    c=mix(c,vec3(.101,.038,.105),smoothstep(.42,.48,t));
    c=mix(c,vec3(.019,.062,.193),smoothstep(.47,.56,t));
    c=mix(c,vec3(.042,.204,.325),smoothstep(.55,.68,t));
    c=mix(c,vec3(.255,.345,.369),smoothstep(.68,.82,t));
    return c;
}
float phase;
vec3 steel(vec3 p,vec3 n,vec3 v){
    vec3 q=p*vec3(2.6,4.2,3.7)+2.4;
    vec3 drift=vec3(fbm3DLow(q),fbm3DLow(q+7.1),fbm3DLow(q-6.2))-.44;
    vec3 a=q+1.32*drift;
    float plumes=fbm3D(a+fbm3DLow(a*2.1));
    float soot=noise3D(p*76.);
    float mist=fbm3D(p*17.+3.*drift);
    float amount=sat(uOpen);
    float fleck=fbm3D(p*86.+mist*1.8);
    float film=.574+(plumes-.48)*(.81+amount*.45)+(mist-.5)*.43+(soot-.5)*.051+(fleck-.49)*.14;
    float nv=sat(dot(n,v));
    film*=sqrt(1.-(1.-nv*nv)*(.16+.12*amount));
    vec3 tint=oxide(film);
    float silver=smoothstep(.54,.74,fbm3D(q*1.27+drift+13.)+.17*(fleck-.5));
    tint=mix(tint,vec3(.445,.46,.47),silver*.83);
    tint=mix(tint,vec3(dot(tint,vec3(.29,.6,.11))),.24-.2*amount);
    float w=well(p);
    float turned=(1.-smoothstep(.131,.137,w))*smoothstep(.36,.38,p.y);
    float polish=smoothstep(.01,.14,1.-max(abs(n.x),max(abs(n.y),abs(n.z))));
    float bare=max(turned,polish*.52);
    tint=mix(tint,vec3(.49,.507,.532),bare);
    float grain=noise3D(p*vec3(14,420,420));
    if(abs(n.x)>.85)grain=noise3D(p*vec3(300,420,14));
    grain=mix(grain,noise3D(vec3(w*460.,7.,2.)),turned);
    float hone=noise3D(p*vec3(27.,870.,870.)+6.);
    float stroke=smoothstep(.74,.91,hone)*(1.-turned)*(1.-abs(n.x));
    float rough=.048+.1*mist+.034*(grain-.5);
    vec3 r=reflect(-v,n);
    r.x+=.032*(grain-.5)+.044*stroke;
    // Bank translated in reflection space. Secondary, low cards pick up side facets.
    float u=r.x+.44*p.x+.18*p.z;
    float sweep=.61*sin(phase+.84);
    float band=u+.36-sweep;
    float key=exp(-sq(band/(.133+rough)))*smoothstep(.25,.6,r.y);
    float strip=exp(-sq((band-.39)/(.035+.32*rough)))*smoothstep(.25,.6,r.y);
    float side=exp(-sq((u+.51+.63*sweep)/.27))*smoothstep(.2,.5,r.z);
    float end=exp(-sq((r.z+.45*p.z+.65-.27*cos(phase))/.19))*smoothstep(.1,.35,r.x);
    float rimLight=exp(-sq((r.y-.26)/.18));
    float glare=exp(-sq((r.x+.52)/.14))*smoothstep(.68,.85,r.y);
    vec3 env=vec3(.194,.205,.225)+.092*r.y;
    env+=vec3(1.05,1.,.94)*(key*.91+strip*.77)*(uLightMode==2?.32:1.);
    env+=vec3(.82,.93,1.)*(side*.51+end*.41+rimLight*(uLightMode==2?3.5:1.2)+glare);
    env+=vec3(.36,.38,.39)*smoothstep(.66,.96,r.y);
    if(uLightMode==3)env=env*.56+vec3(1.9)*smoothstep(.62,.95,-r.z);
    // Tangential polish scatters light across each circular flat.
    vec2 axis=vec2(p.x+.625,abs(p.z)-.21)/max(.00001,w);
    float fan=dot(axis,vec2(cos(.55+sweep),sin(.55+sweep)));
    env*=mix(1.,.27+1.28*exp(-sq(fan/.36)),turned*smoothstep(.92,.99,n.y));
    float ao=1.;
    for(int i=1;i<=4;i++){
        float h=.014*float(i*i);
        ao-=.215*sat(1.-shape(p+n*h)/h);
    }
    ao*=.38+.62*smoothstep(.0,.11,p.y);
    vec3 f=mix(tint,vec3(.87),pow(1.-nv,5.));
    return env*f*ao*(.71+.19*grain+.2*fleck+.085*soot+.32*stroke)+.003;
}
vec3 draw(vec2 xy){
    bool close=uCamMode==1;
    vec3 target=close?vec3(-.368,.348,.148):vec3(0,.144,0);
    vec3 v=normalize(vec3(.59,.94,1.));
    vec3 right=normalize(cross(vec3(0,1,0),v)),up=cross(v,right);
    vec2 uv=(xy-.5*uResolution)/uResolution.y;
    vec3 ro=target+4.*v;
    vec3 ray=normalize((right*uv.x+up*uv.y)*(close?.186:.436)-v);
    float ground=-ro.y/ray.y;
    float t=(.45-ro.y)/ray.y;
    for(int i=0;i<112;i++){
        float d=shape(ro+t*ray);
        if(d<.00009)return steel(ro+t*ray,normalAt(ro+t*ray),-ray);
        t+=d*.96;
        if(t>ground)break;
    }
    vec3 p=ro+ground*ray;
    float gap=max(0.,outline(p.xz,vec2(.9,.49),.105));
    float s=.012,sh=1.;
    vec3 lamp=normalize(vec3(-.54+.36*sin(phase+.84),.95,-.56));
    for(int i=0;i<28;i++){
        float d=shape(p+s*lamp);
        sh=min(sh,3.2*d/s);
        s+=max(.009,d);
        if(s>1.3||sh<.002)break;
    }
    float dust=.61+.35*fbm3DLow(p*5.)+.24*noise3D(p*297.)+.13*noise3D(p*65.);
    float light=.36+.74*exp(-.83*sq(p.x+.74)-.75*sq(p.z+.5));
    return vec3(.046,.051,.058)*dust*light*(.27+.73*sat(sh))*(.24+.76*smoothstep(0.,.18,gap))+.003;
}
void main(){
    phase=2.*PI*fract(uTime/3.);
    vec3 c=.5*(draw(gl_FragCoord.xy+vec2(.23,.24))+draw(gl_FragCoord.xy-vec2(.23,.24)));
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
