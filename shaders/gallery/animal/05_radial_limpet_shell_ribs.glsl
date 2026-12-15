#version 300 es
// Radial limpet-shell ribs
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-animal-lib-05-radial-limpet-shell-ribs
precision highp float;
precision highp int;
uniform vec2 uResolution;
out vec4 fragColor;
const float PI=3.14159265359, TAU=6.28318530718;
float sat(float x){return clamp(x,0.,1.);}
float gauss(float x){return exp(-x*x);}
mat2 spin(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
float rand(vec2 cell){
    uvec2 k=uvec2(ivec2(cell)); uint h=k.x*1597334677u+k.y*3812015801u+1136930381u;
    h=(h^(h>>16u))*2246822519u;return float(h^(h>>13u))/4294967295.;
}
float noise2(vec2 p){
    vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(rand(i),rand(i+vec2(1,0)),f.x),mix(rand(i+vec2(0,1)),rand(i+1.),f.x),f.y);
}

uniform float uTime;
uniform float uOpen;
uniform int uCamMode,uLightMode;
float sq(float x){return x*x;}
float fb(vec2 p){
    mat2 m=mat2(1.68,1.31,-1.31,1.68);
    float v=.49*noise2(p);
    p=m*p;v+=.26*noise2(p);
    p=m*p;v+=.15*noise2(p);
    return v+.10*noise2(m*p);
}
// Project each ray from the worn apex onto the elliptical margin.
vec3 growth(vec2 p){
    vec2 apex=vec2(-.29,.09),q=spin(-.24)*p/vec2(1.13,.85)-apex;
    float d=length(q),k=dot(q,apex)/max(d,.00001);
    float r=d/(sqrt(1.-dot(apex,apex)+k*k)-k);
    float a=atan(q.y,q.x+1.e-8);
    float ph=23.*a+1.28*sin(4.*a)+.57*sin(9.*a+.9*r)+.34*sin(13.*a-1.7*r)+.48*sin(4.*r+2.*a);
    float crest=sq(.5+.5*cos(ph));
    float spur=sq(.5+.5*cos(2.*ph+.7*sin(7.*a+r)));
    float wear=smoothstep(.09,.44,r);
    float ribs=crest*(.069+.021*sin(8.*a)+.014*cos(15.*a))+.019*spur;
    float age=r*(1.-.02*sin(5.*a+.8*r)-.017*sin(3.*a)-wear*ribs*.71);
    return vec3(age,a,crest);
}
float cleft(vec2 p){
    vec2 v=spin(-.58)*p;
    return abs(v.y-.84+.125*(fb(p*4.)-.5)+.075*sin(5.*v.x));
}
float bed(vec2 p){
    vec2 v=spin(-.46)*p;
    float block=fb(v*vec2(1.6,3.6)+.19*noise2(p*5.));
    return .195*(block-.46)+.017*(noise2(p*25.)-.5)-.059*gauss(cleft(p)/.036);
}
// Intermittent pauses in secretion leave raised lips behind the growing edge.
float lip(float age){
    float x=age*21.+.46*sin(age*19.)+.31*sin(age*31.);
    float i=floor(x);
    float w=rand(vec2(i,44.));
    return gauss((fract(x)-.53)/(.064+.075*w))*(.16+.84*w);
}
float cap(vec2 p){
    vec3 g=growth(p);
    float r=g.x;
    float layers=.009*(noise2(vec2(r*26.,1.))-.5)+.006*(noise2(p*17.)-.5);
    return .73*(1.-(sqrt(r*r+.019)-.13784)/.8716)+layers*smoothstep(.15,.55,r)*(1.-smoothstep(.95,1.,r));
}
vec2 map(vec2 p){
    float h=bed(p);
    float s=cap(p);
    // Transfer bed relief to the outer skirt, with full conformance at contact.
    float skin=s+h*smoothstep(.62,.95,1.-s);
    return vec2(max(-.023,max(h,skin)),skin-h);
}
// Clearance over distance penumbra after Inigo Quilez, softshadow().
float shadow(vec3 p,vec3 l){
    float vis=1.,t=.009;
    for(int i=0;i<32;i++){
        vec3 q=p+t*l;
        float h=q.z-map(q.xy).x;
        vis=min(vis,6.*h/t);
        t+=max(.009,.49*h);
        if(vis<.01||q.z>.81)break;
    }
    return sat(vis);
}
float relief(vec2 p,bool shell){
    if(!shell)return .012*(fb(spin(-.46)*p*vec2(33,61))-.5)+.003*noise2(p*227.);
    vec3 g=growth(p);
    float x=g.x+.012*(fb(15.*p)-.5);
    return smoothstep(.10,.4,x)*(.006*lip(x)+.0024*noise2(vec2(x*127.,3.))+.002*noise2(vec2(x*49.,8.)))+.0022*fb(p*135.);
}
vec3 shade(vec3 pt,vec3 view,vec3 key){
    vec2 p=pt.xy;
    vec2 m=map(p);
    bool pool=m.x<=-.023;
    bool shell=m.y>0.&&!pool;
    vec2 e=vec2(.0016,0.);
    vec2 slope=vec2(map(p+e).x-map(p-e).x,map(p+e.yx).x-map(p-e.yx).x);
    slope+=vec2(relief(p+e,shell)-relief(p-e,shell),relief(p+e.yx,shell)-relief(p-e.yx,shell));
    vec3 n=normalize(vec3(-slope,2.*e.x));
    float fine=fb(133.*p),patina=fb(11.*p);
    vec3 c;
    float ao=1.,wet=.45;
    if(shell){
        vec3 g=growth(p);
        float r=g.x,a=g.y;
        vec2 arc=vec2(cos(a),sin(a));
        float streak=fb(arc*15.+p*2.3);
        float ring=noise2(vec2(36.*r+.7*patina,1.));
        float ink=smoothstep(.38,.67,streak+.26*(patina-.5)+.14*(ring-.5)+.21*(fine-.5));
        c=mix(vec3(.62,.45,.265),vec3(.085,.048,.031),ink);
        float lime=smoothstep(.64,.85,patina+.126*g.z+.35*(1.-smoothstep(.05,.43,r))+.21*(fine-.5));
        c=mix(c,vec3(.665,.635,.525),lime);
        float edge=lip(r+.010*(fb(15.*p)-.5));
        c*=.65+.44*fine+.29*ring+.27*edge;
        c=mix(c,c*vec3(.52,.62,.54),smoothstep(.88,1.04,r+.086*(patina-.5)));
        ao=(.68+.32*g.z)*(.51+.49*smoothstep(0.,.095,m.y));
        wet=.064+.21*smoothstep(.65,1.,r);
    }else{
        float algae=smoothstep(.5,.76,patina+.22*(fine-.5));
        c=mix(vec3(.051,.066,.073),vec3(.112,.124,.057),algae);
        c*=.29+1.24*fine+.51*patina;
        ao=.18+.82*smoothstep(.0,.16,-m.y);
        wet=.08+.18*(1.-smoothstep(-.04,.012,pt.z));
    }
    if(pool){
        float depth=-.023-max(bed(p),bed(p)+m.y);
        c*=exp(-18.*max(0.,depth));
        vec2 shore=vec2(bed(p+e)-bed(p-e),bed(p+e.yx)-bed(p-e.yx))/(2.*e.x);
        n=normalize(vec3(-.48*shore*exp(-depth*165.)+.04*(patina-.5),1.));
        wet=.88;
    }
    float sh=shadow(pt+vec3(0,0,.004),key);
    float direct=sat(dot(n,key))*sh;
    float spec=pow(sat(dot(n,normalize(view+key))),65.)*sh;
    vec3 sky=vec3(.20,.26,.34)*(.44+.56*n.z);
    vec3 sun=vec3(1.29,1.095,.86);
    vec3 col=c*(sky+sun*direct)+wet*(sun*spec+.09*smoothstep(.2,.9,reflect(-view,n).z)*vec3(.6,.79,1.));
    if(pool){
        vec3 ray=reflect(-view,n);
        float skyVis=smoothstep(.39,.81,ray.z+.15*(fb(p*1.9)-.5));
        col+=vec3(.052,.092,.134)*skyVis*(.32+.68*sh);
    }
    return col*ao;
}
vec3 render(vec2 uv){
    float phase=TAU*fract(uTime/3.);
    vec3 light=normalize(vec3(.97*cos(phase),-.27+.39*sin(phase),.52+.15*sin(phase)));
    if(uLightMode==2)light=normalize(vec3(-1.,.16,.21));
    if(uLightMode==3)light=normalize(vec3(.31,1.,.51));
    vec3 v=normalize(vec3(.24,-1.,1.04));
    vec3 right=normalize(cross(vec3(0,0,1),v)),up=cross(v,right);
    vec3 target=uCamMode==1?vec3(.17,-.33,.39):vec3(0.,0.,.10);
    vec3 p=target+(right*uv.x+up*uv.y)*(uCamMode==1?.41:1.095);
    p+=v*((.82-p.z)/v.z);
    for(int i=0;i<160;i++){
        float h=p.z-map(p.xy).x;
        if(h<.00021)break;
        p-=v*(h*.42);
    }
    return shade(p,v,light);
}
// ACES fit, Krzysztof Narkowicz
vec3 film(vec3 x){return sqrt(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.));}
void main(){
    vec2 uv=gl_FragCoord.xy-.5*uResolution;
    float px=2./min(uResolution.y,.75*uResolution.x);
    vec3 c=film(.5*(render((uv+vec2(.23,.19))*px)+render((uv-vec2(.23,.19))*px)));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
