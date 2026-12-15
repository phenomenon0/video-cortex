#version 300 es
// Gecko toe-pad lamellae
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-animal-lib-03-gecko-toe-pad-lamellae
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
float grain(vec2 p){return .52*noise2(p)+.30*noise2(3.7*p)+.18*noise2(12.6*p);}
uniform float uTime;
uniform int uCamMode, uLightMode;
uniform float uOpen;
float bend[3];
float sq(float x){return x*x;}
// Polynomial smooth union, Inigo Quilez (original study).
float joinD(float a,float b,float k){return min(a,b)-.25*sq(max(0.,k-abs(a-b)))/k;}
float sizeOf(int i){return i==0?.83:i==1?1.:.91;}
float angle(int i){return i==0?-.356:i==1?.038:.373;}
vec3 local(vec3 p,int i){
    float j=float(i)-1.;
    p.xy=spin(-angle(i))*(p.xy-vec2(-.87-.05*j*j,.305*j));
    float scale=sizeOf(i);
    // Inverse circular bend. Arc length labels stay attached to the neutral axis.
    float x=max(0.,p.x-1.01*scale),r=bend[i];
    if(x>0.){
        p.x=1.01*scale+r*atan(x,max(.001,r+p.z));
        p.z=length(vec2(x,max(0.,r+p.z)))-r;
    }
    p.x/=scale;
    p.y-=.056*sin(3.5*p.x+j)*sin(1.63*p.x);
    p.z+=.055*gauss((p.x-.34)/.23);
    return p;
}
float widthAt(float t){
    return .138-.043*gauss((t-.34)/.18)+.129*gauss((t-1.26)/.43)-.058*smoothstep(1.52,1.94,t);
}
vec3 rows(vec3 q,int i){
    float y=q.y/widthAt(q.x),a=abs(y-.03*sin(12.*q.x));
    float x=q.x*(11.9+float(i)*.42)+.55*sin(4.*q.x);
    float phase=x-1.15*a+.62*y*y+.105*sin(14.*q.x+4.*y+float(i))+.025*sin(30.*q.x+17.*y);
    float mask=smoothstep(.41,.73,q.x)*(1.-smoothstep(1.65,1.84,q.x))*smoothstep(.003,.072,q.z);
    mask*=(1.-smoothstep(.72,.98,a))*smoothstep(.0,.162,a);
    float f=fract(phase);
    float h=smoothstep(.0,.185,f)*(1.-smoothstep(.31,1.,f))*(1.-.27*a);
    return vec3(phase,mask,h);
}
float toe(vec3 q,int i){
    float t=clamp(q.x,0.,1.91),w=widthAt(t);
    float h=.118-.043*smoothstep(1.54,1.91,t);
    vec3 e=vec3((q.x-t)/.078,q.y/w,q.z/h);
    vec3 b=rows(q,i);
    float d=.083*(length(e)-1.)-.014*b.y*b.z;
    float x=clamp(q.x-1.91,0.,.212);
    vec3 nail=q-vec3(1.91+x,.018*x,.012+x*(2.6*x-.22));
    return joinD(d,length(nail)-.052*pow(max(0.,1.-x/.212),.78)-.001,.022);
}
vec2 field(vec3 p){
    float d=(length((p-vec3(-1.25,0,-.085))/vec3(.726,.561,.226))-1.)*.211;
    float id=-1.;
    for(int i=0;i<3;i++){
        vec3 q=local(p,i);
        float s=toe(q,i);
        if(s<d)id=float(i);
        d=joinD(d,s,.064);
    }
    return vec2(d,id);
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    float e=.0008;
    return normalize(k.xyy*field(p+k.xyy*e).x+k.yyx*field(p+k.yyx*e).x+
        k.yxy*field(p+k.yxy*e).x+k.xxx*field(p+k.xxx*e).x);
}
// Nearest two seeded scale centres and the gradient within each scale.
vec4 scaleAt(vec2 uv){
    vec2 g=uv*31.;
    float a=9.,b=9.,id=0.;vec2 v=vec2(0);
    for(int j=-1;j<=1;j++)for(int k=-1;k<=1;k++){
        vec2 cell=floor(g)+vec2(j,k);
        vec2 r=g-cell-.18-.64*vec2(rand(cell),rand(cell+45.));
        float d=dot(r,r);
        b=min(b,max(d,a));
        if(d<a){a=d;v=r;id=rand(cell+68.);}
    }
    return vec4(v,smoothstep(.0,.23,b-a),id);
}
vec3 canopy(vec2 p){
    float m=.74*noise2(p*1.38+3.)+.26*noise2(spin(.8)*p*3.1);
    vec3 bg=mix(vec3(.004,.014,.017),vec3(.029,.076,.062),smoothstep(.29,.81,m));
    for(int j=0;j<16;j++){
        vec2 c=vec2(rand(vec2(j,7)),rand(vec2(j,2)))*vec2(3.,2.4)-vec2(1.5,1.2);
        bg+=vec3(.036,.056,.032)*(1.-smoothstep(.09,.174,length(p-c)))*sq(rand(vec2(j,88)));
    }
    return bg;
}
vec3 shade(vec3 p,float id,vec3 v){
    int i=max(0,int(id));
    vec3 q=id<0.?p:local(p,i);
    vec3 n=normalAt(p);
    vec3 row=rows(q,i);
    float mask=id<0.?0.:row.y;
    float bed=id<0.?0.:smoothstep(.44,.73,q.x)*(1.-smoothstep(1.62,1.87,q.x))*smoothstep(.013,.094,q.z);
    float root=id<0.?0.:smoothstep(.33,.81,q.x);
    vec2 uv=mix(p.xy,spin(angle(i))*q.xy+vec2(-.87,.305*(id-1.)),root)+mix(p.z,q.z,root)*vec2(.12,.51);
    vec4 sc=scaleAt(uv+.013*noise2(uv*31.));
    float mott=grain(uv*5.5)+.16*(sc.w-.5);
    vec3 skin=mix(vec3(.12,.044,.024),vec3(.56,.284,.103),smoothstep(.29,.59,mott));
    skin=mix(skin,vec3(.88,.62,.33),smoothstep(.59,.74,mott));
    skin*=(.64+.36*sc.z)*(.75+.43*grain(uv*103.));
    skin=mix(skin,vec3(.41,.155,.073),.33*root);
    skin=mix(skin,vec3(.265,.086,.046)*(.7+.55*grain(q.xy*96.)),bed);
    vec2 slope=sc.xy*(1.12-.60*sc.z);
    float f=fract(row.x);
    float lip=smoothstep(.01,.18,f)*(1.-smoothstep(.53,1.0,f));
    float tuft=noise2(vec2(row.x*5.8,q.y*362.+.7*sin(row.x*6.)));
    float fuzz=.43*tuft+.57*grain(vec2(row.x*3.5,q.y*138.));
    lip=mix(lip,1.,.34);
    vec3 blade=mix(vec3(.37,.119,.076),mix(vec3(.71,.46,.317),vec3(.94,.808,.593),.28+.64*grain(q.xy*11.)),.22+.68*lip+.13*fuzz);
    blade+=vec3(.19,.16,.11)*gauss((f-.18)/.062)*(.5+fuzz);
    blade*=.51+.52*fuzz+.44*grain(uv*vec2(141,282));
    vec3 albedo=mix(skin,blade,mask);
    float claw=id<0.?0.:smoothstep(1.956,1.998,q.x);
    albedo=mix(albedo,mix(vec3(.117,.043,.014),vec3(.94,.633,.27),smoothstep(1.98,2.12,q.x)),claw);
    n=normalize(n+vec3(slope,0.)*(1.-max(bed,mask))*(1.-claw));
    vec3 l=normalize(uLightMode==2?vec3(-1,.4,.12):uLightMode==3?vec3(.55,.74,-.65):vec3(-.68,.83,.46));
    float sh=1.,t=.007;
    // Clearance penumbra estimate after Inigo Quilez.
    for(int j=0;j<20;j++){
        float d=field(p+n*.003+l*t).x;
        sh=min(sh,9.*sat(d/t));
        t+=max(.004,d);
        if(sh<.01||t>.72)break;
    }
    float rim=1.-sat(dot(v,n));
    float cavity=mix(.97,.52+.48*row.z,mask);
    vec3 light=vec3(.146,.168,.179)*(.56+.44*n.z)+vec3(1.15,.95,.74)*sat(.23+.8*dot(n,l))*(.18+.82*sh);
    float shine=pow(sat(dot(n,normalize(v+l))),38.)*sh;
    float through=pow(sat(dot(-v,l)),3.)*(.25+.75*rim);
    vec3 scatter=vec3(1.,.29,.09)*through*(.1+.58*mask+.45*claw);
    return scatter+cavity*(albedo*light+vec3(1,.43,.18)*sq(rim)*(.12+.57*sat(dot(l,n)+.2))+shine*(.18-.13*mask+.23*claw));
}
vec3 render(vec2 uv){
    vec3 v=normalize(vec3(-.22,-.535,1.));
    vec3 right=normalize(cross(vec3(0,1,0),v)),up=cross(v,right);
    vec3 center=uCamMode==1?vec3(.36,.018,.102):vec3(.001,-.045,0);
    vec3 start=center+(right*uv.x+up*uv.y)*(uCamMode==1?.363:1.112)+v*.92;
    float t=0.;
    for(int j=0;j<175;j++){
        vec3 p=start-t*v;
        vec2 d=field(p);
        if(d.x<.00034)return shade(p,d.y,v);
        t+=.51*d.x;
        if(t>2.33)break;
    }
    return canopy(uv);
}
// ACES fitted curve by Krzysztof Narkowicz.
void main(){
    float phase=TAU*fract(uTime/3.);
    for(int i=0;i<3;i++){
        float curl=.5+.5*cos(phase-1.05*float(i)-.44);
        bend[i]=1./(.069+1.13*sq(curl));
    }
    vec3 c=vec3(0.);
    const vec2 taps[4]=vec2[4](vec2(-.36,-.13),vec2(.13,-.36),vec2(.36,.13),vec2(-.13,.36));
    for(int i=0;i<4;i++)c+=render(spin(-.067)*((2.*(gl_FragCoord.xy+taps[i])-uResolution)/min(uResolution.y,.75*uResolution.x)));
    c*=.22;
    c=pow(clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.),vec3(.45455));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
