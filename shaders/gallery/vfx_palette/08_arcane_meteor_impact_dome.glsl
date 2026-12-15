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
// 08_arcane_meteor_impact_dome.glsl
// Craggy dark obsidian arcane meteor rock embedded at the center of a dark wet
// tiled obsidian arena floor, enclosed in a translucent hemispherical
// refractive cyan-cobalt shockwave dome with Fresnel rim highlight, concentric
// glowing white-cyan and cobalt ground plasma shock rings, and rising golden
// ember sparks.
// ============================================================================

const float PI = 3.14159265359;
const float TAU = 6.28318530718;

// Locked Unified Arcane Palette
const vec3 PAL_OBSIDIAN   = vec3(0.03, 0.05, 0.12);
const vec3 PAL_COBALT     = vec3(0.08, 0.32, 0.98);
const vec3 PAL_CYAN       = vec3(0.10, 0.85, 1.00);
const vec3 PAL_GOLD       = vec3(1.00, 0.68, 0.18);
const vec3 PAL_WHITE_GOLD = vec3(1.00, 0.96, 0.86);

// ============================================================================
// Hashing & Procedural Noise
// ============================================================================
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

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
}

float noise2D(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i + vec2(0.0, 0.0));
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float noise3D(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    vec3 u = f * f * (3.0 - 2.0 * f);

    float n000 = hash12(i.xy + vec2(0.0, 0.0) + i.z * 17.13);
    float n100 = hash12(i.xy + vec2(1.0, 0.0) + i.z * 17.13);
    float n010 = hash12(i.xy + vec2(0.0, 1.0) + i.z * 17.13);
    float n110 = hash12(i.xy + vec2(1.0, 1.0) + i.z * 17.13);

    float n001 = hash12(i.xy + vec2(0.0, 0.0) + (i.z + 1.0) * 17.13);
    float n101 = hash12(i.xy + vec2(1.0, 0.0) + (i.z + 1.0) * 17.13);
    float n011 = hash12(i.xy + vec2(0.0, 1.0) + (i.z + 1.0) * 17.13);
    float n111 = hash12(i.xy + vec2(1.0, 1.0) + (i.z + 1.0) * 17.13);

    float nx00 = mix(n000, n100, u.x);
    float nx10 = mix(n010, n110, u.x);
    float nx01 = mix(n001, n101, u.x);
    float nx11 = mix(n011, n111, u.x);

    return mix(mix(nx00, nx10, u.y), mix(nx01, nx11, u.y), u.z);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * noise2D(p);
        p = rot * p * 2.03 + vec2(11.7, 5.3);
        a *= 0.5;
    }
    return v;
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * noise3D(p);
        p = p * 2.04 + vec3(7.3, 13.1, 5.7);
        a *= 0.5;
    }
    return v;
}

// 3D Voronoi returning (F1, F2 - F1) for meteor craters and arcane cracks
vec2 voronoi3D(vec3 x) {
    vec3 n = floor(x);
    vec3 f = fract(x);
    float f1 = 8.0;
    float f2 = 8.0;
    for (int k = -1; k <= 1; k++) {
        for (int j = -1; j <= 1; j++) {
            for (int i = -1; i <= 1; i++) {
                vec3 g = vec3(float(i), float(j), float(k));
                vec3 o = hash33(n + g);
                vec3 r = g + o - f;
                float d = dot(r, r);
                if (d < f1) {
                    f2 = f1;
                    f1 = d;
                } else if (d < f2) {
                    f2 = d;
                }
            }
        }
    }
    float s1 = sqrt(max(0.0, f1));
    float s2 = sqrt(max(0.0, f2));
    return vec2(s1, s2 - s1);
}

mat2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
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
// Credits: glsl-studies/credit.md#shader-vfx_palette-lib-08-arcane-meteor-impact-dome
// David Hoskins hash, Narkowicz ACES fit, Quilez tetrahedral normal.
// Original arcane palette and Seedream moodboard provenance retained.
float ph,t,R,power,em;
vec3 key;
const vec3 blue=vec3(.012,.14,1.),ice=vec3(.09,.82,1.4),fire=vec3(1.,.235,.016);
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float sat(float x){return clamp(x,0.,1.);}
float rock(vec3 p){
    vec3 q=p-vec3(-.032,.255,0);
    q.x-=q.y*.28;
    float d=length(q*vec3(.95,.83,1.08))-.50;
    d=max(d,dot(q,vec3(-.79,.56,.25))-.383);
    d=max(d,dot(q,vec3(.49,.79,.36))-.421);
    d=max(d,dot(q,vec3(-.23,-.24,.94))-.376);
    d=max(d,abs(dot(q,vec3(.79,-.36,.49)))-.424);
    d=max(d,dot(q,vec3(-.52,.64,-.56))-.382);
    return d+.127*(noise3D(p*5.1)-.5)+.054*abs(noise3D(p*11.)-.46)
             +.021*(noise3D(26.*p)-.5)+.009*(noise3D(53.*p)-.5);
}
// Splinters ejected around the socket, confined to individual angular sectors.
float spall(vec3 p,float count,float radius,float width,float spin){
    float a=atan(p.z,p.x+.00001)+spin;
    float best=1.;
    float index=a*count/TAU;
    for(int j=-1;j<=1;j++){
    float id=floor(index)+float(j);
    vec3 h=hash33(vec3(mod(id,count),count,13.));
    vec2 v=rot2((id+.5)*TAU/count-spin)*p.xz;
    vec3 q=vec3(v.x-radius-width*(h.y-.5),p.y,v.y);
    q.xy=rot2(.35+.94*h.x)*q.xy;
    q.yz=rot2(.51*h.z-.25)*q.yz;
    float s=width*(.16+.44*h.z);
    best=min(best,max(max(abs(q.x)-s,abs(q.y)-.41*s),max(abs(q.z)-min(.67*s,.72*radius*PI/count),dot(q,vec3(.63,.59,.5))-.51*s)));
    }
    return best;
}
float field(vec3 p){
    float d=rock(p);
    if(p.y<.32 && length(p.xz)>.22){
        float chips=.018*(noise3D(p*48.)-.5)+.032*(noise3D(p*18.)-.5);
        d=min(d,spall(p,16.,.52,.242,.13)+chips);
        d=min(d,spall(p,38.,.695,.143,.35)+chips*.65);
    }
    return d;
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);float e=.00145;
    return normalize(k.xyy*field(p+e*k.xyy)+k.yyx*field(p+e*k.yyx)+k.yxy*field(p+e*k.yxy)+k.xxx*field(p+e*k.xxx));
}
vec3 basalt(vec3 p,vec3 rd){
    vec3 n=normalAt(p);
    float grit=fbm3(p*44.);
    vec3 w=p+.086*(fbm3(p*9.)-.5)+.027*(grit-.5);
    vec2 cell=voronoi3D(w*3.65);
    float edge=cell.y+.055*(grit-.48);
    float heat=(.32+power)*smoothstep(.25,.65,fbm3(p*3.+1.)+.21-.45*p.y);
    float fiss=bell(edge/.024)+.116*bell(edge/.098);
    fiss+=.35*bell(voronoi3D(w*10.).y/.044)*smoothstep(.45,.7,grit);
    float ao=sat(.32+field(p+n*.054)*11.)*(.42+.58*smoothstep(0.,.12,p.y));
    float shade=1.;
    for(int i=1;i<=6;i++){
        float d=.012*float(i*i);
        shade=min(shade,sat(5.*field(p+n*.008+key*d)/d));
    }
    vec3 pores=vec3(noise3D(p*164.),noise3D(p*152.+7.),noise3D(p*183.+5.));
    n=normalize(n+.32*(pores-.5)+.12*(noise3D(p*65.)-.5));
    heat*=.18+.82*smoothstep(-.04,.035,-rock(p)+.018);
    vec3 ref=reflect(rd,n);
    float fres=pow(1.-sat(dot(n,-rd)),4.);
    float gloss=pow(sat(dot(ref,key)),22.);
    vec3 c=vec3(.049,.079,.145)*(.09+shade*sat(dot(n,key)))*(.36+grit);
    c+=vec3(.48,.74,1.)*shade*gloss*(.17+sq(grit));
    c+=ice*(.04+.92*fres)*sat(.35+dot(n,normalize(vec3(-.7,.6,-.6))));
    c+=blue*(.026+.45*fres)*sat(.5+ref.x);
    c+=fire*.22*em*heat*sat(-n.y+.18);
    c=c*ao+em*heat*(fire*2.8+vec3(.8,.8,.22)*bell(edge/.013))*fiss;
    return c;
}
vec3 floorLight(vec3 p,vec3 rd){
    vec2 x=p.xz;
    float r=length(x);
    vec2 uv=rot2(.46)*x/.82+.46;
    float tile=hash12(floor(uv));
    vec2 seam=.5-abs(fract(uv)-.5);
    float d=min(seam.x,seam.y);
    float grain=fbm2(x*18.+tile);
    float wet=fbm2(x*2.+2.);
    float gloss=smoothstep(.29,.64,wet)*smoothstep(.003,.017,d);
    float ripple=grain-.48;
    float visibility=smoothstep(.27,.58,length(x+key.xz*.29/max(.3,key.y)));
    vec3 c=vec3(.025,.044,.092)*(.34+tile*.32+grain*.64)*(.25+.75*visibility);
    c+=vec3(.09,.17,.31)*gloss*pow(sat(dot(reflect(rd,vec3(0,1,0)),key)),12.);
    c*=.32+.68*smoothstep(.003,.013,d);
    c+=ice*.046*bell((d-.014)/.004)*grain;
    // Reflection of the grazing membrane in patches of standing water.
    vec3 refl=normalize(reflect(rd,vec3(0,1,0))+vec3(ripple,.0,noise2D(x*83.)-.5)*.19);
    float b=dot(p,refl);
    float miss=length(p-refl*min(b,0.))-R;
    c+=em*gloss*(blue*.19*bell(miss/.17)+ice*.4*bell(miss/.032)+fire*.28*bell((x.x+.06+ripple*.54)/.23)*bell((x.y-.7)/.72));
    c*=smoothstep(.31,.61,r);
    float warp=.066*(fbm2(x*6.)-.48);
    float base=r-R;
    vec3 plasma=ice*(.28*bell(base/.072)+2.4*bell(base/.012))+blue*.34*bell(base/.25);
    for(int i=0;i<2;i++){
        float age=fract(ph+.5*float(i)+.019);
        float delta=r+warp*(.6+age)-mix(.41,2.09,age*(1.6-.6*age));
        float fade=smoothstep(0.,.105,age)*(1.-smoothstep(.45,1.,age));
        plasma+=mix(ice,blue,age)*fade*max(.05,.72+2.*ripple)*(1.65*bell(delta/.014)+.32*bell(delta/.073)+.46*bell((delta+.044)/.006));
    }
    vec2 axis=x/max(r,.01);
    float fault=abs(fbm2(axis*6.5+x*2.7+.48*ripple)-.44);
    float contact=1.;
    if(r<.93){
        contact=smoothstep(.001,.094,field(p+vec3(0,.026,0)));
        contact=mix(contact,1.,smoothstep(.78,.93,r));
        c*=.19+.81*contact;
    }
    plasma+=fire*power*(.15+2.3*bell(fault/.022))*bell((r-.47)/.24)*(.23+.77*contact);
    c+=em*plasma*(.42+.88*grain)*(.58+.42*smoothstep(.0,.01,d));
    return mix(c,vec3(.005,.009,.028),smoothstep(1.72,6.,r));
}
vec3 shell(vec3 n,float incidence){
    float rim=1.-incidence;
    vec3 flow=n*3.2+vec3(cos(t),sin(t),cos(t+1.3))*.48;
    float warp=fbm3(flow);
    float f=fbm3(flow*1.76+warp*2.);
    float arc=abs(f-.456);
    float strength=smoothstep(.28,.65,warp)*(.058+rim*rim*2.6);
    float crest=bell((n.y+.16*(warp-.5)-1.44*fract(ph-.22))/.104)*smoothstep(0.,.15,fract(ph-.22));
    vec3 c=blue*(.011+.22*rim*rim+.074*crest);
    c+=ice*(.36*pow(rim,3.)+2.*pow(rim,10.)+.21*bell(n.y/.044));
    c+=strength*(ice*(1.1*bell(arc/.012)+.16*bell(arc/.055))+blue*.32*bell(arc/.13))*(.68+3.*crest);
    return c;
}
vec3 sparks(vec3 ro,vec3 rd,float end){
    vec3 c=vec3(0);
    for(int i=0;i<86;i++){
        vec3 h=hash33(vec3(float(i),1.7,9.));
        float age=fract(ph-hash11(float(i)*13.9+.11)*.89);
        float a=TAU*h.x+.7*age;
        float r=.46+(.16+h.z*.82)*age;
        float y=age*(2.96+h.y*1.14-3.6*age);
        vec3 p=vec3(r*cos(a),y,r*sin(a));
        vec3 v=vec3((r-.46)/max(age,.001)*cos(a)-.7*p.z,2.96+h.y*1.14-7.2*age,(r-.46)/max(age,.001)*sin(a)+.7*p.x)*.012;
        vec3 oc=p-ro;
        float b=dot(oc,rd);
        if(b>end || y<0.)continue;
        vec3 s=oc-rd*b;
        v-=rd*dot(v,rd);
        float dist=length(s-v*clamp(dot(s,v)/max(dot(v,v),1e-8),0.,1.));
        float size=.00165+.0037*sq(h.z);
        c+=(vec3(3.,1.5,.29)*bell(dist/size)+fire*.48*bell(dist/(4.*size)))*smoothstep(.01,.12,age)*(1.-smoothstep(.46,.79,age));
    }
    return c;
}
vec3 sampleScene(vec2 offsetPx){
    ph=fract(uTime/3.); t=TAU*ph;
    float openAmt=sat(uOpen);
    power=.67-.39*cos(t+.65);
    R=1.075+.26*openAmt-.069*cos(t+.15);
    em=uLightMode==1?.036:1.+openAmt*.26;
    key=normalize(uLightMode==2?vec3(1,.15,.23):uLightMode==3?vec3(.2,.48,-1.):vec3(-.68,.91,.35));
    vec2 uv=(gl_FragCoord.xy+offsetPx-.5*uResolution)/max(1.,uResolution.y);
    bool macro=uCamMode==1;
    vec3 ro=macro?vec3(.85,1.1,2.42):vec3(.14,2.02,4.23);
    vec3 fw=normalize(vec3(0,macro?.33:.32,0)-ro),right=normalize(cross(fw,vec3(0,1,0)));
    vec3 rd=normalize(fw*(macro?2.15:1.61-.18*openAmt)+uv.x*right+uv.y*cross(right,fw));
    float b=dot(ro,rd);
    float offset=length(ro-b*rd);
    float h=sqrt(max(0.,R*R-offset*offset));
    vec3 origin=ro,dir=rd;
    vec3 n=(ro+rd*(-b-h))/R;
    bool inside=offset<R && n.y>0.;
    if(inside){
        origin=n*R;
        dir=refract(rd,n,1./1.008);
    }
    float end=-origin.y/min(dir.y,-.0001);
    float start=max(0.,-dot(origin,dir)-.91);
    float limit=min(end,-dot(origin,dir)+.91);
    bool solid=false;
    if(length(cross(origin,dir))<.91){
        float prev=start;
        for(int i=0;i<152 && start<limit;i++){
            float d=field(origin+dir*start);
            if(d<.00062){
                if(d<0.)for(int j=0;j<5;j++){
                    float mid=.5*(prev+start);
                    if(field(origin+mid*dir)<0.)start=mid;else prev=mid;
                }
                end=start;solid=true;break;
            }
            prev=start;start+=.48*min(d,max(.0,origin.y+dir.y*start-.18)+.038);
        }
    }
    vec3 p=origin+dir*end;
    vec3 col=solid?basalt(p,dir):floorLight(p,dir);
    if(inside){
        float farHit=-2.*dot(origin,dir);
        vec3 back=(origin+dir*farHit)/R;
        if(farHit<end && back.y>0.)col+=.44*em*shell(back,sat(dot(back,dir)));
        float path=min(end,farHit);
        col=col*exp(-path*vec3(.27,.15,.05))+blue*.019*path*em;
        col+=shell(n,sat(-dot(n,rd)))*(.19+.81*em);
    }
    col+=em*(blue*.12*bell((offset-R)/.083)+ice*.32*bell((offset-R)/.014))*smoothstep(-.04,.05,ro.y-b*rd.y);
    col+=em*sparks(ro,rd,inside?(-b-h+end):end);
    col*=max(.35,1.-.59*dot(uv,uv));
    if(uLightMode==1)col=vec3(dot(col,vec3(.27,.60,.13))*2.8);
    return pow(acesFilm(max(col,vec3(.004))),vec3(.4545));
}
void main(){
    vec2 jitter=vec2(.24,.19);
    vec3 color=vec3(0.);
    for(int i=0;i<2;i++){
        color+=sampleScene(jitter);
        jitter=-jitter;
    }
    fragColor=vec4(.5*color,1.);
}
