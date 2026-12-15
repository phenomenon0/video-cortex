#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-minerals-lib-09-crossed-metal-bands-in-an-etched-meteorite
// Crossed metal bands in an etched meteorite
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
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
uniform int uCamMode;
uniform int uLightMode;
uniform float uOpen;
float px,phase;
float sq(float a){return a*a;}
float bell(float a){return exp(-a*a);}
float mask(float d){return 1.-smoothstep(-px*.65,px*.65,d);}

// Horizontal sections of a weathered individual. Depth is measured from cut.
float rim(vec2 p,float z){
    vec2 q=(p+z*vec2(.09,-.04))/vec2(1.16,.89);
    float a=atan(q.y,q.x+1e-7);
    float r=.978+.071*sin(3.*a+.73)+.047*cos(5.*a-.9)+.048*cos(7.*a)
               +.021*sin(11.*a+.39)+.012*sin(17.*a);
    vec2 v=q+z*vec2(.36,.66);
    float erosion=.12*(stone(v*6.)-.5)+.036*(stone((q-z*.53)*33.)-.5);
    return length(q)-r+erosion+.109*sq(z/.32);
}
struct Grain {float edge; float rank; float key; vec2 axis; float width;};
// Project the four octahedral plane normals into a common section.
// Earlier, larger lamellae arrest the growth of younger ones.
void family(vec2 p,vec2 n,float id,float gap,inout Grain g){
    vec2 a=normalize(n);
    vec2 st=vec2(dot(a,p),dot(vec2(-a.y,a.x),p));
    float pitch=gap/length(n);
    float cell=floor(st.x/pitch);
    for(int i=-1;i<=1;i++){
        vec2 k=vec2(cell+float(i),id);
        float seed=randCell(k);
        float x=st.x-(k.x+.20+.6*randCell(k+2.))*pitch;
        float age=randCell(k+7.);
        float l=.49+age*1.49;
        float t=abs(fract(st.y/l+seed)-.5)*2.;
        float w=pitch*(.075+.381*age)*(.64+.67*field(vec2(st.y*4.,seed*90.)));
        w*=1.-smoothstep(.31+age*.38,1.,t);
        w*=.42+.84*smoothstep(.18,.70,field(p*2.1+id));
        float d=abs(x)-w;
        float rank=(w*.86-d*.14)*(.56+age+.55*seed);
        if(w>.00065 && d<.005 && (g.edge>.005 || (d<0. && (g.edge>=0. || rank>g.rank)) || (g.edge>=0. && d<g.edge)))
            g=Grain(d,rank,seed,a,w);
    }
}
vec3 face(vec2 p,float edge){
    float grain=field(p*490.)-.5;
    float mottling=stone(p*47.)-.5;
    vec2 point=p+(.0034*mottling+.0008*grain)+.005*(stone(p*8.)-.5);
    Grain g=Grain(1.,-1.,.5,vec2(1.,0.),.1);
    family(point,vec2(.598,.426),3.,.093,g);
    family(point,vec2(.598,1.626),19.,.126,g);
    family(point,vec2(1.282,-1.078),27.,.098,g);
    family(point,vec2(-1.282,-.122),41.,.119,g);
    vec2 st=vec2(dot(p,g.axis),dot(p,vec2(-g.axis.y,g.axis.x)));
    float needles=field(st*vec2(390.,14.)+g.key*25.)-.5;
    float polish=field(rot(.58)*p*vec2(2.,560.))-.5;
    vec2 light=vec2(cos(phase),sin(phase));
    float sweep=.84*sin(phase+.37);
    if(uLightMode==2){light=rot(.22*sin(phase))*vec2(.92,.392);sweep=-.45+.23*cos(phase);}
    if(uLightMode==3){light=rot(.36*sin(phase))*vec2(-.3,.954);sweep=.59+.12*cos(phase);}
    float u=dot(p,vec2(.87,.42))-sweep;
    float env=.036+.35*bell(u/.39)+.147*bell((u+.77)/.19)+.095*bell((u-.67)/.11);
    if(uLightMode==2) env=.044+.28*bell(u/.23);
    if(uLightMode==3) env=.05+.33*bell((p.y-sweep)/.34);
    float flash=sq(dot(g.axis,light));
    float part=field(vec2(st.x*89.,st.y*3.)+71.*g.key);
    float subgrain=smoothstep(.45,.57,part);
    float m=env*(.35+1.06*flash+.50*g.key+.42*subgrain)+.015*flash;
    float twin=field(rot(.43)*st*vec2(530.,7.)+g.key*36.);
    m*=1.+.44*needles+.33*mottling+.29*(twin-.5);
    // Fine intergrowth occupies the gaps between coarser crystals.
    vec2 v=rot(.695)*point;
    float lace=field(v*vec2(32.,530.));
    float mesh=field(rot(-1.07)*point*vec2(45.,328.));
    float patches=stone(p*13.);
    float comb=field(rot(.094)*p*vec2(690.,17.));
    float bg=env*(.075+.82*mix(lace,mesh,smoothstep(.38,.62,patches))+.32*comb*comb)+.008;
    vec3 metal=mix(vec3(.84,.905,1.)*bg,mix(vec3(.85,.94,1.),vec3(1.,.946,.87),g.key)*m,mask(g.edge));
    float line=bell((g.edge+.001)/(.00076+px*.28));
    float ditch=bell((g.edge+.0038)/(.00165+px*.24));
    metal*=1.-.35*ditch;
    metal*=1.-.47*bell((g.edge-.0005)/(.0007+.35*px));
    metal+=vec3(1.,.96,.88)*line*(.022+env*(.4+flash));
    metal*=1.+.3*grain+.26*polish;
    vec2 q=rot(-.32)*(p-vec2(.45,-.165));
    float sulfide=length(q*vec2(.64,1.))-.066+.021*mottling+.046*(stone(p*14.)-.5);
    sulfide=min(sulfide,length(q-vec2(-.094,.018))-.022+.016*mottling);
    float ore=stone(q*77.);
    vec3 bronze=vec3(.31,.198,.095)*(.24+.32*grain+.64*ore*ore)*(.19+env);
    bronze+=vec3(.48,.35,.21)*smoothstep(.56,.79,ore)*(.12+sq(light.y)*.16);
    metal=mix(metal,bronze,mask(sulfide));
    metal*=1.-.88*bell(sulfide/.004);
    metal+=vec3(.56,.51,.42)*bell((sulfide-.009)/.004)*env;
    metal+=vec3(.37,.35,.31)*bell((edge+.011)/.0035)*(.64+p.y*.42);
    return mix(metal,vec3(.054,.03,.017),smoothstep(-.009,0.,edge+.01*mottling));
}
vec3 side(vec2 p,float z){
    vec2 e=vec2(.002,0.);
    vec3 n=normalize(vec3(rim(p+e.xy,z)-rim(p-e.xy,z),rim(p+e.yx,z)-rim(p-e.yx,z),rim(p,z-.002)-rim(p,z+.002)));
    vec2 q=vec2(dot(p,vec2(.92,-.33))+.13*p.y,z+.67*p.y);
    float f=stone(q*31.),grit=stone(q*186.);
    float rust=smoothstep(.42,.74,f+.38*(grit-.5));
    vec3 oxide=mix(vec3(.066,.061,.054),vec3(.14,.063,.027),rust);
    vec3 key=normalize(vec3(-.63,-.74,.83));
    float lit=max(0.,dot(n,key));
    float spec=bell((1.-dot(n,normalize(vec3(-.37,-.81,.51))))/.09);
    return (oxide*(.37+lit)*(.26+1.4*grit)+.14*spec*grit)*(.16+.84*smoothstep(0.,.26,.32-z));
}
vec3 render(vec2 uv){
    vec2 p=rot(-.32)*vec2(uv.x,(uv.y-.135)/.72);
    vec2 ray=rot(-.32)*vec2(0.,.964);
    float d=rim(p,0.);
    if(d<=0.)return face(p,d);
    if(d<.55){
        float lo=0.;
        for(int i=1;i<=56;i++){
            float hi=.32*float(i)/56.;
            if(rim(p+hi*ray,hi)<=0.){
                for(int j=0;j<6;j++){
                    float mid=(lo+hi)*.5;
                    if(rim(p+mid*ray,mid)>0.)lo=mid;else hi=mid;
                }
                return side(p+hi*ray,hi);
            }
            lo=hi;
        }
    }
    vec2 floorP=p+.32*ray;
    float contact=rim(floorP,.32);
    float castD=rim(floorP-vec2(.18,.08),0.);
    float ao=1.-.91*exp(-max(0.,contact)*13.);
    float shadow=.22+.78*smoothstep(-.23,.28,castD);
    return vec3(.063,.073,.085)*ao*shadow*(.88+.26*stone(floorP*3.)+.13*(field(floorP*270.)-.5))*(1.-.22*length(uv));
}
void main(){
    phase=TAU*fract(uTime/3.);
    px=max(2.77/uResolution.x,2./uResolution.y);
    vec2 center=vec2(0.);
    if(uCamMode==1){px*=.395;center=vec2(.31,.09);}
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)*px+center;
    vec2 off=vec2(.24,-.21)*px;
    vec3 c=max(vec3(.001),.5*(render(uv-off)+render(uv+off)));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    // Filmic curve by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    fragColor=vec4(c,1.);
}
