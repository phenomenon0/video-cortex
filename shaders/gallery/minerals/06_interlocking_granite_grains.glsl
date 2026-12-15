#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-minerals-lib-06-interlocking-granite-grains
// Interlocking granite grains
precision highp float;
precision highp int;
uniform vec2 uResolution;
out vec4 fragColor;

const float TAU = 6.28318530718;
mat2 rot(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }
// randCell uses the two multiply/xorshift rounds of Austin Appleby’s public-domain
// fmix32 from MurmurHash3: https://github.com/aappleby/smhasher/blob/master/src/MurmurHash3.cpp
float randCell(vec2 id) {
    uvec2 k=uvec2(ivec2(floor(id)));
    uint b=(k.x*1664525u+1013904223u) ^ (k.y*747796405u);
    b=(b^(b>>16u))*2246822519u;
    b=(b^(b>>13u))*3266489917u;
    return float(b>>8u)*(1./16777216.);
}
float field(vec2 p) {
    vec2 k=floor(p), s=fract(p);
    s=s*s*(3.-2.*s);
    return mix(mix(randCell(k),randCell(k+vec2(1,0)),s.x),
               mix(randCell(k+vec2(0,1)),randCell(k+1.),s.x),s.y);
}
float stone(vec2 p) {
    mat2 octave=mat2(1.82,1.07,-1.07,1.82);
    float v=.55*field(p);
    p=octave*p+8.3; v+=.26*field(p);
    p=octave*p+5.7; v+=.13*field(p);
    return v+.06*field(octave*p);
}

uniform float uTime;
uniform float uOpen;
uniform int uCamMode;
uniform int uLightMode;
const float H=.202;
vec3 eye,L;
float px;
float sq(float x){return x*x;}
vec2 slice(vec3 p){return p.xy+p.z*vec2(.68,.41);}
float wall(vec3 p){
    vec2 a=abs(p.xy);
    float d=max(a.x-1.,a.y-.69);
    d=max(d,max(dot(p.xy,vec2(.76,-.65))-.99,dot(p.xy,vec2(-.64,.77))-.925));
    d=max(d,max(dot(p.xy,vec2(.88,.47))-1.11,dot(p.xy,vec2(-.8,-.6))-1.06));
    d=max(d,dot(p.xy,vec2(-.14,-.99))-.738);
    vec2 q=slice(p)+p.z*vec2(-1.5,1.4);
    vec2 r=p.xy+vec2(1.26,-1.34)*p.z;
    float split=.091*(stone(q*5.)-.5)+.076*(stone(r*7.)-.5)
               +.021*(stone(r*44.)-stone(q*29.));
    return d+split+max(0.,abs(p.z)-.164)*.56;
}
vec3 normalAt(vec3 p){
    float e=max(.001,px*1.25);
    vec2 k=vec2(e,0.);
    return normalize(vec3(wall(p+k.xyy)-wall(p-k.xyy),wall(p+k.yxy)-wall(p-k.yxy),wall(p+k.yyx)-wall(p-k.yyx)));
}
// Oriented crystal growth fronts in solid space. A later population fills
// the residual melt between the large subhedral feldspars.
struct Grain{vec3 local; float id; float phase; float rim; float edge;};
Grain grow(vec3 p,bool early){
    vec3 c=floor(p);
    float best=8.,nextD=8.;
    Grain g;
    for(int z=-1;z<=1;z++)for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
        vec3 k=c+vec3(x,y,z);
        vec2 id=k.xy+vec2(43.,97.)*k.z;
        float r=randCell(id+24.),m=randCell(id+63.);
        vec3 v=p-k-.12-.76*vec3(randCell(id),randCell(id+11.),randCell(id-16.));
        v.xy=rot(r*TAU)*v.xy;
        v.xz=rot(m*2.8)*v.xz;
        vec3 a=abs(v);
        float b=max(a.x*.66,max(a.y*1.38,a.z*1.12))+.052*length(a);
        float d=early?b-(.146+.448*m):mix(length(v),b,m<.4?.74:.21)-.36*randCell(id+5.);
        if(d<best){nextD=best;best=d;g=Grain(v,r,m,d,0.);}
        else nextD=min(nextD,d);
    }
    g.edge=nextD-best;
    return g;
}
vec3 surface(vec3 p,vec3 n,bool cut){
    vec2 q=slice(p);
    float band=stone(q*3.1);
    float grit=stone(q*124.);
    vec3 warp=vec3(stone(q*25.),stone(q*23.+17.),stone(q*27.-9.))-.5;
    Grain g=grow(p*10.7+.185*warp,true);
    float margin=g.rim-.005-.35*(band-.5);
    bool pink=margin<0.;
    float rubble=stone(q*52.+warp.xy*.5);
    float micro=stone(q*214.);
    float fines=smoothstep(.57,.73,rubble+.31*(micro-.5)+.082*exp(-abs(margin)*20.));
    if(!pink)g=grow(p*29.+1.32*warp+vec3(4.,2.,7.),false);
    // Fine accessories in interstices and embayments along the crystal rims.
    if(fines>.2 && (!pink || margin>-.038 || fines>.966)){
        g=grow(p*87.+warp*1.8,false);
        pink=false;
    }
    vec2 v=slice(g.local)+g.id*17.;
    float cloud=stone(v*4.);
    float sheet=field(v*vec2(4.,21.));
    float h=.54*cloud+.46*g.id;
    float kind=g.phase+.52*(band-.5)+.105*fines;
    vec3 base;
    float shine=.05;
    if(pink){
        base=mix(vec3(.47,.26,.229),vec3(.92,.712,.61),h);
        float perthite=stone(vec2(7.,46.)*v+warp.xy*.9);
        base+=.134*smoothstep(.56,.72,perthite)*cloud-.05*(1.-sheet);
        base-=vec3(.02,.062,.055)*smoothstep(.45,.72,rubble);
        base*=.91+.14*step(.0,g.local.x);
    }else if(kind<.4){
        base=mix(vec3(.52,.485,.435),vec3(.99,.95,.83),h);
        base+=.095*(sheet-.5)-.12*smoothstep(.55,.78,grit);
    }else if(kind<.82){
        base=mix(vec3(.14,.15,.17),vec3(.68,.69,.70),.5*h+.5*rubble);
        base*=.75+.39*smoothstep(.1,.67,g.edge);
        base+=.18*smoothstep(.62,.78,micro)*sheet;
        shine=.064;
    }else{
        base=mix(vec3(.042,.034,.031),vec3(.24,.213,.181),h*h);
        base+=vec3(.24,.195,.14)*smoothstep(.51,.85,sheet)*grit;
        shine=.084;
    }
    float seam=exp(-g.edge*28.);
    // Short cracks follow a crystal-local plane and terminate at the next grain.
    float plane=abs(g.local.y+.28*g.local.x+.023*(micro-.5)-.15*(g.id-.5));
    float crack=exp(-plane*(pink?95.:49.))*smoothstep(.28,.6,cloud);
    float pits=smoothstep(.675,.86,micro+.13*seam+.11*fines);
    base*=1.-.22*seam+.53*(grit-.5)-.38*crack-.39*pits;
    base=max(vec3(.032),base+.14*(micro-.5));
    shine*=max(.04,1.-.84*pits-.69*crack);
    vec3 axis=vec3(cos(g.id*TAU),sin(g.id*TAU),.5);
    vec3 ns=normalize(n+(cut?.018+.075*pits:.34)*(axis+warp*2.));
    float diffuse=max(dot(ns,L),0.);
    vec3 c=base*base*(vec3(.18,.20,.24)+1.07*diffuse*vec3(1.,.94,.84));
    vec3 r=reflect(-eye,ns);
    vec3 delta=normalize(L*2.5-p)-r;
    float window=exp(-sq(delta.x/.22)-sq(delta.y/.13)-sq(delta.z/.32));
    c+=shine*(cut?2.2:1.4)*window;
    if(!cut){
        float shade=1.;
        for(int i=1;i<=8;i++){
            float t=.0017*float(i*i);
            if(p.z+L.z*t>H)break;
            float hit=smoothstep(-.35,.36,wall(p+L*t)/t);
            shade=min(shade,mix(1.,hit,smoothstep(0.,.27*t,H-p.z-L.z*t)));
        }
        c*=(.52+.48*shade)*(.55+.45*smoothstep(-H,H,p.z));
        // Broad fill from a low reflector on the viewer's side.
        float fill=max(0.,dot(ns,normalize(vec3(.18,-1.,.22))));
        c+=base*base*vec3(.16,.174,.195)*fill*(.34+.66*smoothstep(-H,H,p.z));
    }
    return c;
}
vec3 render(vec2 xy){
    vec3 right=normalize(cross(vec3(0,0,1),eye));
    vec3 o=xy.x*right+xy.y*cross(eye,right);
    vec3 top=o+eye*((H-o.z)/eye.z);
    vec3 ray=-eye/eye.z;
    float t=0.,d=wall(top);
    if(d<0.)return surface(top,vec3(0,0,1),true);
    for(int i=0;i<74;i++){
        t+=max(.00028,.38*d);
        if(t>2.*H)break;
        vec3 p=top+t*ray;
        d=wall(p);
        if(d<.00023)return surface(p,normalAt(p),false);
    }
    vec3 floorP=top+2.*H*ray;
    float gap=max(.0,wall(floorP));
    float shade=1.;
    for(int i=0;i<14;i++){
        float z=(float(i)+.5)*2.*H/14.;
        float a=wall(floorP+L*(z/L.z));
        shade=min(shade,smoothstep(-.016-.35*z,.016+.35*z,a));
    }
    float tex=stone(floorP.xy*8.)+.36*field(floorP.xy*300.);
    return vec3(.037,.042,.047)*(.32+.68*shade)*(1.-.78*exp(-gap*14.))*(.69+.42*tex)*exp(-.34*dot(xy,xy));
}
// Filmic fit by Krzysztof Narkowicz.
vec3 film(vec3 x){
    return pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(.45455));
}
void main(){
    float a=TAU*fract(uTime/3.);
    eye=normalize(vec3(.39,-.88,1.06));
    L=normalize(vec3(-.57+.95*cos(a),.82+.44*sin(a),1.05+.42*sin(a)));
    if(uLightMode==2)L=normalize(vec3(-1.,.23,.26));
    if(uLightMode==3)L=normalize(vec3(.48,1.,.45));
    if(uLightMode==1)L=normalize(vec3(-.42,-.36,1.));
    px=max(2.62/uResolution.x,1.94/uResolution.y)*(uCamMode==1?.4:1.);
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
    if(uCamMode==1)p+=vec2(.08,.09);
    vec2 off=vec2(.25,-.19)*px;
    vec3 c=max(vec3(.018),.5*(film(render(p-off))+film(render(p+off))));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
