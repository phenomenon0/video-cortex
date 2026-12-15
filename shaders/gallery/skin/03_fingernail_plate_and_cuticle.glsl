#version 300 es
// Fingernail plate, lunula, eponychium cuticle, and fingertip skin specimen.
// WebGL2 / GLSL ES 3.00 standalone procedural study.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI = 3.14159265;

// --- Math & Hash Utilities (NaN-proof) ---

float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }
float safePow(float x, float y) { return pow(max(x, 1e-6), y); }

vec3 safeNorm(vec3 v) {
    return v * inversesqrt(max(dot(v, v), 1e-12));
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-6);
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float hash21(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.52;
    mat2 rot = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * noise2(p);
        p = rot * p * 2.04 + vec2(11.3, 7.1);
        a *= 0.48;
    }
    return v;
}

// Hoskins hash, Quilez quadratic blends and Narkowicz filmic curve.
// See THIRD_PARTY_NOTICES.md and credit.md#shader-skin-lib-03-fingernail-plate-and-cuticle
// Local coordinates in mm. Growth is towards +Z.
float bell(float a){return exp(-a*a);}
float widthAt(float z){return 5.74+.23*sin(.23*z+.43)-.35*smoothstep(4.,8.,z);}
float root(float x){return -6.28+.056*x*x+.00092*sq(x*x)+.06*x+.065*sin(1.8*x);}
float endAt(float x){return 8.25-.042*x*x-.00153*sq(x*x)+.04*x+.041*sin(2.7*x);}
float partAt(float x){return 6.65-.05*x*x-.00127*sq(x*x)+.035*x+.083*sin(2.7*x)+.04*sin(6.2*x);}
float top(vec2 q){return 13.33-.043*sq(q.x)-.00026*sq(sq(q.x))-.009*sq(max(q.y+2.,-6.))+.021*sin(q.x*1.8+.2*q.y);}
float thickness(float z){return .36+.17*smoothstep(-7.,7.,z);}
vec3 flex(vec3 p){p.y+=sat(uOpen)*.003*sq(max(p.z+7.,0.));return p;}
float fold(vec2 q){
    return smax(abs(q.x)-widthAt(q.y)+.16+.052*sin(1.24*q.y+.4*q.x),root(q.x)-q.y,2.25);
}
vec2 scene(vec3 P){
    vec3 p=flex(P);
    float z=p.z,x=p.x-.035*z,h=p.y-top(vec2(x,z)),t=thickness(z);
    float side=abs(x)-widthAt(z);
    float profile=smax(side,smax(root(x)-z-.78,z-endAt(x),.3),2.18);
    float plate=smax(.77*profile, .84*(abs(h+.5*t)-.5*t),.19);
    float f=fold(vec2(x,z));

    float lip=.10+.061*sin(3.*x+.5*z)+.032*sin(x*7.)+.016*sin(16.*x+1.4*z)+.009*sin(x*29.+z);
    float gap=z-partAt(smax(-5.56,smin(x,5.56,.98),.98));
    float level=-t+.018;
    level=mix(level,.063,smoothstep(-.38,-.13,f+lip));
    level+=.65*smoothstep(-.045,.61,f)*bell((f-.88)/1.7);
    level=mix(level,-t-.47,smoothstep(0.,1.19,gap));
    level+=.41*smoothstep(1.6,3.85,gap);
    float behind=smoothstep(-.3,1.7,root(smax(-5.1,smin(x,5.1,1.8),1.8))-z);
    level+=.42*smoothstep(6.48,8.1,abs(x));
    level+=behind*(.59+.27*bell((z+14.)/2.8));
    float joint=z+13.1-.033*x*x+.12*sin(1.8*x)+.056*sin(x*4.1);
    level-=.15*bell(joint/.26)+.095*bell((joint+1.25-.1*x)/.19);
    float r=8.42+.55*smoothstep(5.,16.,-z)-.3*smoothstep(0.,7.,z);
    vec3 pad=vec3((p.x-.014*z)/r,(p.y-6.33)/7.27,max(z-2.1,0.)/8.25);
    float flesh=(length(pad)-1.)*7.;
    // Flatten the pad into contact, support the bed out to the detachment arc.
    float support=smax(abs(x)-6.53,z-partAt(smax(-5.56,smin(x,5.56,.98),.98))-.42,1.8);
    support=smax(support,abs(p.y-9.1)-4.42,1.25);
    flesh=smin(flesh,support,1.15);
    flesh=smax(flesh,(h-level)*.62, .24);
    flesh=smax(flesh,-P.y,.65);
    return vec2(flesh,plate);
}
float dist(vec3 p){vec2 d=scene(p);return min(d.x,d.y);}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);float e=.009;
    return safeNorm(k.xyy*dist(p+k.xyy*e)+k.yyx*dist(p+k.yyx*e)+k.yxy*dist(p+k.yxy*e)+k.xxx*dist(p+k.xxx*e));
}
float shade(vec3 p,vec3 l){
    float t=.064,s=1.;
    for(int i=0;i<30;i++){
        float d=dist(p+t*l);
        s=min(s,4.5*d/t);
        if(s<.025||t>32.)break;
        t+=max(.055,d*.82);
    }
    return sat(s);
}
float grain(vec2 q){
    vec2 w=q+vec2(noise2(q*1.3),noise2(q*1.51+3.))*.21;
    vec2 r=mat2(.8,.6,-.6,.8)*w;
    float a=noise2(r*vec2(1.3,5.)), b=noise2((w*vec2(1.,-1.))*mat2(.92,.39,-.39,.92)*vec2(.95,4.));
    float valley=smoothstep(.18,.54,min(a,b));
    float crack=abs(noise2(r*vec2(.95,2.65))-.49);
    return .042*min(a,b)+.009*valley+.013*noise2(w*10.)+.006*noise2(q*21.)
          -.019*bell(crack/.083)*noise2(w*1.64);
}
float fibers(vec2 q){
    float u=q.x/widthAt(q.y)*5.8+.025*sin(.95*q.y+q.x*.6);
    return .008*noise2(vec2(u*3.6,q.y*.36))+.0035*noise2(vec2(u*10.,q.y*.86))+.0018*noise2(vec2(u*21.,q.y*2.5));
}
vec3 render(vec2 off){
    float phase=2.*PI*fract(uTime/3.);
    float az=.91+.25*cos(phase),el=.93+.135*sin(phase);
    vec3 v=vec3(sin(az)*cos(el),sin(el),cos(az)*cos(el));
    vec3 right=vec3(cos(az),0.,-sin(az)),up=cross(v,right);
    bool macro=uCamMode==1;
    vec2 uv=(gl_FragCoord.xy+off-.5*uResolution)/uResolution.y*(macro?9.3:26.7);
    vec3 target=macro?vec3(2.34,12.7,-4.34):vec3(0,8.85,.65);
    vec3 ro=target+right*uv.x+up*uv.y+v*33.;
    float floorT=ro.y/v.y,t=max(0.,(ro.y-14.9)/v.y);
    bool hit=false;
    for(int i=0;i<260;i++){
        if(t>=floorT)break;
        float d=dist(ro-t*v);
        if(d<.003){hit=true;break;}
        t+=.54*d;
    }
    vec3 P=ro-v*(hit?t:floorT);
    vec3 L=normalize(vec3(-.85+.57*sin(phase),1.28,.13-.48*cos(phase)));
    if(uLightMode==2)L=normalize(vec3(-1,.21,.18));
    if(uLightMode==3)L=normalize(vec3(-.52,.28,-1));
    if(uLightMode==1)L=normalize(vec3(-.6,1,.48));
    if(!hit){
        float shadow=shade(P+vec3(0,.03,0),L);
        float pool=bell(length(P.xz-vec2(-9,6))/24.);
        return vec3(.063,.092,.124)*(.35+.8*pool)*(.27+.73*shadow)*(.88+.21*fbm2(P.xz*.45));
    }
    vec3 N=normalAt(P),p=flex(P);
    vec2 q=vec2(p.x-.035*p.z,p.z);
    float x=q.x,z=q.y,f=fold(q),a=z-partAt(x);
    vec2 ids=scene(P);
    bool nail=ids.y<ids.x;
    float ao=1.;
    for(int i=1;i<=4;i++){
        float r=.087*float(i*i);
        ao-=.19*sat(1.-1.48*dist(P+r*N)/r);
    }
    float visibility=shade(P+.032*N,L);
    float m=fbm2(q*.73)-.48;
    vec3 base,n=N;
    float rim=0.,rough=.33;
    vec2 e=vec2(.022,0.);
    if(nail){
        float u=x/widthAt(z)*5.8;
        float streak=noise2(vec2(u*8.,z*.91))-.5;
        float luna=1.-smoothstep(-.36,.39,z+4.08+.04*x+.131*x*x+m*.51+streak*.08);
        rim=smoothstep(-.13,.21,a+m*.32+.11*streak);
        base=vec3(.561,.225,.199)+vec3(.095,.068,.068)*(m+streak*.22);
        base+=vec3(.066,.092,.084)*bell((z+.5+.19*x)/3.2);
        base+=vec3(.051,.062,.054)*(fbm2(q*2.7)-.5);
        base-=vec3(.036,.058,.05)*bell((abs(x)-4.63)/.77);
        base-=vec3(.105,.088,.066)*bell((a+.54)/.52);
        base=mix(base,vec3(.74,.58,.53),luna*.67);
        base=mix(base,vec3(.695,.612,.469)+.29*m+.07*streak,rim);
        base*=1.-.26*bell((f+.34)/.41)*(1.-rim);
        base+=vec3(.027,.026,.023)*(noise2(vec2(u*15.,z*1.5))-.5);
        base*=exp(-vec3(.05,.09,.095)*thickness(z)/max(.42,dot(v,N)));
        base=mix(base,vec3(.68,.46,.41),sat(uOpen)*.26*smoothstep(-2.,5.,z));
        n=normalize(N-vec3(fibers(q+e)-fibers(q-e),0.,fibers(q+e.yx)-fibers(q-e.yx))/(2.*e.x));
        // Increasing surface wear towards the older, distal portion of the plate.
        float wear=smoothstep(-5.,7.,z)*fbm2(q*5.);
        float pits=noise2(q*25.)-.5;
        n=normalize(n+vec3(pits,0.,noise2(q*19.+7.)-.5)*(.007+.025*wear));
        rough=.098+.048*rim+.054*m+.047*wear+.016*pits;
        base+=.022*pits+.039*(wear-.25);
    }else{
        vec2 st=vec2(7.7*atan(x,max(.05,p.y-6.3)+max(z-3.,0.)*.86),z-.74*(p.y-12.)*smoothstep(2.,8.,z));
        float dry=(1.-smoothstep(-.07,.36,f+.37*m+.12*noise2(st*8.)))*(1.-smoothstep(4.3,6.4,z))*smoothstep(9.,11.,p.y);
        vec3 g=vec3(grain(st+e)-grain(st-e),0.,grain(st+e.yx)-grain(st-e.yx))/(2.*e.x);
        g.y=-sin(st.x/7.7)*g.x-.74*g.z*smoothstep(3.,8.,z);
        g.z-=.86*sin(st.x/7.7)*g.x*smoothstep(3.,5.,z);
        g.x*=cos(st.x/7.7);
        n=normalize(N-g+N*dot(N,g));
        base=vec3(.51,.222,.144)+vec3(.12,.093,.067)*(m+fbm2(st*3.)-.51);
        base-=vec3(.045,.064,.031)*bell((f-.52)/1.43);
        base=mix(base,vec3(.72,.51,.41)+m*.2,.61*dry);
        base*=.779+7.5*grain(st);
        base*=1.-.18*bell((f+.12)/.125);
        base+=.032*(noise2(st*18.)-.5);
    }
    float nv=sat(dot(n,v)),nl=dot(n,L);
    vec3 wrap=vec3(.58,.28,.17);
    vec3 light=max(vec3(0),(nl+wrap)/(1.+wrap));
    vec3 diffuse=base*(vec3(.121,.138,.17)+.88*light*mix(vec3(.35,.15,.1),vec3(1),visibility));
    vec3 R=reflect(-v,n);
    vec3 card=normalize(vec3(-.61+.79*sin(phase),1.,-.56+.26*cos(phase))-.05*(P-vec3(0,13,0)));
    float glint=bell((R.x-card.x)/rough)*bell((R.z-card.z)/(.125+rough))*smoothstep(.0,.6,R.y);
    float sheen=safePow(sat(dot(n,normalize(v+L))),nail?68.:31.);
    vec3 spec=vec3(1.,.97,.94)*(glint*(nail?.65:.086)+sheen*(nail?.14:.093))*visibility;
    spec+=vec3(.46,.63,.85)*safePow(sat(dot(R,normalize(vec3(.95,.26,-.24)))),nail?56.:12.)*(nail?.18:.053);
    vec3 scatter=vec3(.195,.031,.009)*safePow(1.-nv,2.)*(uLightMode==3?1.65:.5);
    return (diffuse+scatter+spec+rim*vec3(.19,.14,.09)*(uLightMode==3?1.:.25))*ao;
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)), 0.0, 1.0);
}
void main(){
    vec3 c=.5*(render(vec2(.24,-.18))+render(vec2(-.24,.18)));
    c=pow(acesToneMap(max(c,vec3(0))*.81),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.299,.587,.114)));
    fragColor=vec4(c,1);
}
