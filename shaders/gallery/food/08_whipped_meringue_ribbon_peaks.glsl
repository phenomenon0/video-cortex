#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// -----------------------------------------------------------------------------
// Constants & Safe Math Helpers
// -----------------------------------------------------------------------------
const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

float safePow(float x, float y) {
    return pow(max(x, 0.0), y);
}

vec3 safeNorm(vec3 v) {
    float l = length(v);
    return (l > 1e-6) ? (v / l) : vec3(0.0, 1.0, 0.0);
}

float safeAtan(float y, float x) {
    return (abs(x) + abs(y) > 1e-6) ? atan(y, x) : 0.0;
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / max(k, 1e-5), 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// -----------------------------------------------------------------------------
// Procedural Noise (Fast Value / Gradient 2D & 3D)
// -----------------------------------------------------------------------------
float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

float noise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);

    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));

    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);

    float nxy0 = mix(nx00, nx10, f.y);
    float nxy1 = mix(nx01, nx11, f.y);
    return mix(nxy0, nxy1, f.z);
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * noise3(p);
        p = p * 2.03 + vec3(13.1, 7.7, 19.3);
        a *= 0.5;
    }
    return v;
}

// -----------------------------------------------------------------------------
// Hoskins hash, Quilez quadratic blends & tetrahedral normal,
// Narkowicz filmic fit. See THIRD_PARTY_NOTICES.md and credit.md
// #shader-food-lib-08-whipped-meringue-ribbon-peaks
float sq(float a){return a*a;}
float sat(float a){return clamp(a,0.,1.);}
float px;
// Inverse arc-length map for the turn left by the departing whisk.
vec3 pull(vec3 p){
    float y=p.y-.93;
    if(y>0.){
        vec2 v=vec2(.42-p.x,y);
        float a=min(safeAtan(v.y,v.x),2.16);
        vec2 n=vec2(cos(a),sin(a));
        p.x=.42-dot(v,n);
        float along=.42*a+dot(v,vec2(-n.y,n.x));
        p.y=.93+mix(y,along,smoothstep(.0,.14,max(y,-v.x+.19)));
    }
    p.z-=.10*sin(3.35*p.y)-.028;
    p.x+=.095*sq(max(0.,1.-p.y/.93));
    return p;
}
float body(vec3 p){
    vec3 q=pull(p);
    float h=max(0.,q.y);
    q.z*=.90+.36*smoothstep(.52,1.76,h);
    float r=length(q.xz);
    float a=safeAtan(q.z,q.x)+h*(2.35-.63*h);
    a+=.16*sin(2.*a+.67*h)+.062*sin(3.*a-2.*h);
    float fold=sin(2.5*a+.29*sin(a+4.*h));
    float flute=.62-sqrt(.020+fold*fold);
    float lobe=.099*sin(3.*a+.9*h)+.07*cos(2.*a-1.7*h);
    float rad=smin(.845,.845-1.15*(h-.30),.37);
    rad=smax(rad,.224-.245*(h-.93),.238);
    rad-=.066*sq(max(1.-h/.17,0.));
    float flaring=.29+.71*smoothstep(.015,.43,h);
    float fluteEdge=sin(3.5*a+.85*sin(2.*a-h)+.63);
    flute+=.32*(.61-sqrt(.016+fluteEdge*fluteEdge));
    float d=r-rad*(1.+flaring*(lobe+.34*flute+.029*sin(9.*a+2.*sin(3.*a)+h)));
    d-=.014*sin(6.*a+4.*h)*smoothstep(0.,.35,h)*(1.-smoothstep(.69,1.04,h));
    d=smax(d,h-1.8,.014);
    return smax(d,-p.y-.01,.115);
}
float foam(vec3 p){
    // Uneven drag and compression of the lower mass.
    vec3 q=p;
    float w=1.-smoothstep(.48,1.08,p.y);
    q.x+=w*.039*sin(p.z*7.+p.y*5.);
    q.z+=w*.029*sin(8.*p.x-5.*p.y);
    float d=body(q);
    vec3 b=p-vec3(-.385,.264,-.014);
    b.xz=rot2(2.89)*b.xz;
    float small=body(b/vec3(.40,.506,.49))*.40;
    d=smin(d,small,.138);
    vec3 skirt=q-vec3(.15,.11,.17);
    skirt.xz=rot2(-.74)*skirt.xz;
    float roll=length(skirt/vec3(.74,.25,.53))-1.;
    float base=smin(d,.305*roll,.079);
    return smax(base,-p.y-.013,.064);
}
float plate(vec3 p){
    float r=length(p.xz);
    float y=p.y-.095*smoothstep(1.13,1.76,r);
    vec2 v=vec2(r-1.73,abs(y+.046)-.014);
    return length(max(v,0.))+min(max(v.x,v.y),0.)-.032;
}
float shadow(vec3 p,vec3 l){
    float s=1.,t=.023;
    for(int i=0;i<48;i++){
        vec3 b=p+t*l;
        float d=foam(b);
        s=min(s,2.25*d/t);
        if(s<.01||b.y>1.5||t>2.6)break;
        t+=max(.008,d*.32);
    }
    return smoothstep(-.16,1.,s);
}
float scene(vec3 p,bool food){return food?foam(p):plate(p);}
vec3 normalAt(vec3 p,bool food){
    vec2 k=vec2(1,-1);
    float e=.00055;
    return safeNorm(k.xyy*scene(p+e*k.xyy,food)+k.yyx*scene(p+e*k.yyx,food)
                   +k.yxy*scene(p+e*k.yxy,food)+k.xxx*scene(p+e*k.xxx,food));
}
float skin(vec3 p){
    vec3 q=pull(p);
    q.xz=rot2(-q.y*(2.35-.63*q.y))*q.xz;
    float b=noise3(p*138.);
    float a=safeAtan(q.z,q.x)+.055*noise3(q*6.);
    vec3 stroke=vec3(cos(a),sin(a),.024*q.y);
    float drag=.00072*(noise3(stroke*37.)-.5)+.00036*(noise3(stroke*95.)-.5);
    return drag*smoothstep(.1,.56,length(q.xz))+.0013*noise3(q*vec3(21,4,21))+.00047*noise3(q*vec3(58,6,58))
        -.00045*smoothstep(.71,.96,b)*(1.-smoothstep(.002,.006,px));
}
vec3 shade(vec3 p,vec3 n,vec3 v,bool food){
    vec3 l=normalize(uLightMode==3?vec3(-.34,.49,-1.):uLightMode==2?vec3(-1.,.18,.17):vec3(-.89,.84,.21));
    float sh=shadow(p+.009*n,l);
    float r=length(p.xz);
    if(!food){
        float grain=fbm3(p*12.);
        float fleck=noise3(p*107.);
        vec3 glaze=mix(vec3(.021,.043,.055),vec3(.060,.112,.129),grain);
        glaze*=1.-.48*smoothstep(.78,.95,fleck);
        glaze=mix(glaze,vec3(.24,.11,.051),smoothstep(1.694,1.748,r+.02*(grain-.5)));
        float occ=smoothstep(-.04,.52,foam(p+.06*n));
        float gloss=exp(-sq((reflect(-v,n).x+.55)*3.5)-sq((reflect(-v,n).y-.6)*3.));
        return (glaze*(.29+sh*max(dot(n,l),0.))+.085*gloss*sh)*(.32+.68*occ);
    }
    float ao=.26+.33*sat(foam(p+.08*n)/.08)+.41*sat(foam(p+.25*n)/.25);
    ao*=.47+.53*smoothstep(.0,.22,p.y);
    vec2 e=vec2(.0016,0.);
    vec3 g=(vec3(skin(p+e.xyy),skin(p+e.yxy),skin(p+e.yyx))-skin(p))/e.x;
    vec3 m=normalize(n-g+n*dot(n,g));
    float heat=.53*p.y+.27*n.y+.21*ao+.39*(fbm3(p*6.)-.48)+.12*(noise3(p*63.)-.5);
    float toast=smoothstep(.0,.17,uOpen)*smoothstep(.99-.54*uOpen,1.68-.54*uOpen,heat);
    vec3 ivory=exp(-vec3(.75,1.32,2.04)*toast*(1.+.85*toast*toast));
    float wrap=sat((dot(n,l)+.46)/1.46);
    float thin=smoothstep(-.105,.03,foam(p-n*.14))*smoothstep(.04,.34,p.y);
    vec3 fill=mix(vec3(.084,.09,.105),vec3(.24,.265,.32),.5+.5*n.y);
    fill+=vec3(.034,.039,.043)*dot(m-n,l);
    fill+=vec3(.052,.069,.085)*exp(6.*(dot(reflect(-v,m),normalize(vec3(.92,.08,.26)))-1.));
    vec3 c=fill*ao+vec3(.82,.735,.644)*wrap*(.13+.87*sh)*mix(ao,1.,.51);
    c+=vec3(.65,.45,.26)*thin*(uLightMode==3?1.4:.55);
    vec3 ref=reflect(-v,m);
    float spec=exp(13.*(dot(ref,l)-1.))+.65*exp(59.*(dot(ref,l)-1.));
    float rim=exp(9.*(dot(ref,normalize(vec3(.66,.29,-.83)))-1.));
    float strip=exp(-sq((ref.x+.44)*6.)-sq((ref.y-.82)*4.))*smoothstep(-.12,.35,ref.z);
    float f=.034+.42*safePow(1.-sat(dot(v,m)),4.);
    return c*ivory+ao*f*(1.-.94*toast)*(spec*sh*21.+strip*17.*sh+rim*9.+.29);
}
void main(){
    float phase=TAU*fract(uTime/3.);
    // Closed camera path around the set foam.
    float a=.215+.54*sin(phase-2.51);
    float el=.316+.061*cos(phase-2.51);
    bool macro=uCamMode==1;
    vec3 v=vec3(sin(a)*cos(el),sin(el),cos(a)*cos(el));
    vec3 right=vec3(cos(a),0.,-sin(a));
    vec3 target=macro?vec3(.0,.998,-.02):vec3(-.025,.565,0);
    vec3 ro=target+v*5.;
    px=(macro?1.25:2.19)/uResolution.y;
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)*px;
    vec3 rd=normalize(uv.x*right+uv.y*cross(v,right)-5.*v);
    float t=2.95;
    vec3 bench=ro-rd*(ro.y+.092)/min(-.048,rd.y);
    float grain=fbm3(bench*vec3(.57,1.,2.2));
    float window=exp(-sq((bench.x+.9+.28*bench.z)*.52));
    vec3 c=vec3(.122,.062,.038)*(.59+.85*grain)*(.32+window);
    c=mix(c,vec3(.069,.041,.032),smoothstep(4.,10.,length(bench)));
    for(int i=0;i<320;i++){
        vec3 p=ro+t*rd;
        if(p.y<-.092||t>7.1)break;
        float d=foam(p)*.34;
        float b=plate(p)*.89;
        if(min(b,d)<.00031 || (i==319 && min(b,d)<.002)){
            c=shade(p,normalAt(p,d<b),-rd,d<b);
            break;
        }
        t+=min(b,d);
    }
    c*=.80;
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(clamp(c,.001,.979),vec3(.454545)),1.);
}
