#version 300 es
// Suction cup with a deformable sealing rim
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-animal-lib-10-suction-cup-with-a-deformable-sealing-rim
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uOpen;
uniform float uTime;
uniform int uLightMode; // 0 studio, 1 neutral, 2 grazing, 3 backlit
uniform int uCamMode;   // 1 macro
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
vec2 screen(){return (2.*gl_FragCoord.xy-uResolution)/min(uResolution.y,.95*uResolution.x);}
float pixel(){return 2./min(uResolution.y,.95*uResolution.x);}
float phase;
float joinD(float a,float b,float k){
    float h=max(k-abs(a-b),0.);
    return min(a,b)-.25*h*h/k;
}
vec2 spine(float x){return vec2(.08*sin(2.*x),-.095*x*x+.065*sin(2.4*x));}
float widthAt(float x){return .59-.09*tanh(1.25*x);}
vec3 skinSpace(vec3 p){
    vec2 d=p.yz-spine(p.x);
    return vec3(p.x,d.x,d.y/.76);
}
// The muscular neck stays fixed. The oral disc shortens on one side
// and folds toward its aperture as the compression wave passes.
vec4 frame(vec3 p,float i,out float pulse){
    float side=mod(i,2.)*2.-1.;
    float x=(floor(i*.5)-2.)*.792+.122*side;
    float w=widthAt(x);
    float size=.542*w*(1.+.045*sin(7.6*i));
    pulse=mix(.5-.5*cos(phase-1.68*x-.51*side),1.,sat(uOpen));
    vec3 q=p-vec3(x,spine(x)+w*vec2(.46*side,.696));
    q.yz=spin(side*.408+.083*sin(i*4.))*q.yz;
    q.xz=spin(.11*cos(x*2.4)-.19*x)*q.xz;
    q/=size;
    float freeEnd=smoothstep(-.12,.58,q.z);
    q.xy=spin(.6*sin(i*4.8))*q.xy;
    q.y/=1.-.175*pulse*freeEnd;
    q.x+=.105*pulse*freeEnd*q.y;
    return vec4(q,size);
}
vec3 section(vec3 q,float i,float f){
    float a=atan(q.y,q.x+1.e-7);
    float l=.5+.5*cos(a+.93+i*2.);
    l=l*l*l*f;
    float edge=1.+.028*sin(4.*a+i)+.012*sin(9.*a-i)+.019*cos(3.*a-3.*i)-.125*l;
    float t=length(q.xy)/mix(1.,edge,smoothstep(.08,.62,q.z));
    float h=.73-.209*l-.067*f+.021*sin(3.*a+i)+.009*sin(11.*a+2.*i);
    return vec3(t,h,a);
}
float organ(vec3 q,float i,float f){
    vec3 s=section(q,i,f);
    float r=s.x,z=q.z;
    float top=s.y;
    float stalk=length(vec2(length(q.xy),z*.91))-.666;
    float flare=-joinD((.677+.342*z-r)*.91,top-.041-z,.115);
    float lip=length(vec2(r-.828,(z-top)*1.22))-.147;
    float body=joinD(stalk,flare,.15);
    float hole=r-(.205-.082*f+.028*z);
    float dish=.365+.33*r*r-.112*f-z + (top-.73+.067*f)*smoothstep(.24,.83,r);
    float voidD=-joinD(-joinD(hole,dish,.13),z-.082,.115);
    voidD=-joinD(-voidD,.767-r,.115);
    return joinD(-joinD(-body,voidD,.075),lip,.162);
}
void addCup(vec3 p,float i,inout vec2 d){
    float f;
    vec4 q=frame(p,i,f);
    float b=length(q.xyz)*q.w-1.49*q.w;
    if(b>d.x+.09)return;
    float v=organ(q.xyz,i,f)*q.w;
    if(v<d.x)d.y=i;
    d.x=joinD(d.x,v,.079);
}
vec2 field(vec3 p){
    vec3 u=skinSpace(p);
    vec2 d=vec2((length(u.yz)-widthAt(p.x))*.76,-1.);
    addCup(p,0.,d); addCup(p,1.,d); addCup(p,2.,d); addCup(p,3.,d);
    addCup(p,4.,d); addCup(p,5.,d); addCup(p,6.,d); addCup(p,7.,d);
    addCup(p,8.,d); addCup(p,9.,d);
    return d;
}
vec3 normalAt(vec3 p){
    const vec2 k=vec2(1,-1);
    float e=.00055;
    return normalize(k.xyy*field(p+k.xyy*e).x+k.yyx*field(p+k.yyx*e).x+
                     k.yxy*field(p+k.yxy*e).x+k.xxx*field(p+k.xxx*e).x);
}
// Clearance / travel penumbra estimate by Inigo Quilez (softshadow).
float visibility(vec3 p,vec3 l){
    float t=.013,v=1.;
    for(int j=0;j<28;j++){
        float h=field(p+t*l).x;
        v=min(v,8.*sat(h/t));
        t+=clamp(.72*h,.007,.19);
        if(t>1.15||v<.01)break;
    }
    return v;
}
float heightAt(vec3 p,float id,out vec3 paint){
    vec3 u=skinSpace(p);
    vec2 uv=vec2(p.x,atan(u.y,u.z)*.57);
    float cloud=grain(uv*6.);
    uv+=.019*vec2(noise2(uv*31.),noise2(uv*26.+12.));
    float dots=noise2(uv*74.);
    float m=grain(uv*23.);
    paint=mix(vec3(.072,.014,.026),vec3(.67,.219,.16),smoothstep(.24,.84,cloud*.55+.45*m));
    paint*=1.-.61*smoothstep(.63,.91,dots);
    float relief=.00165*m+.00041*dots;
    if(id<0.)return relief;
    float f;
    vec4 q=frame(p,id,f);
    vec3 s=section(q.xyz,id,f);
    float a=s.z,r=s.x,z=q.z;
    float oral=smoothstep(-.05,.41,z+.25*(1.-r));
    float ring=smoothstep(.64,.84,r);
    float wall=smoothstep(.76,.97,r)*(1.-smoothstep(.37,.71,z));
    float g=grain(q.xy*6.+id+q.z*.65);
    float channels=a*(44.+floor(6.*sin(id)))+1.9*sin(6.*a+id)+.7*sin(13.*a+id)+.5*sin(9.*r+3.*a);
    float ribs=pow(max(0.,.5+.5*cos(channels)),2.)*(.46+.95*g)*smoothstep(.16,.36,r)*(1.-smoothstep(.59,.815,r));
    vec3 flesh=mix(vec3(.56,.177,.127),vec3(.99,.64,.417),g);
    flesh=mix(flesh,vec3(.98,.774,.596),.42*ring);
    flesh*=1.-ribs*vec3(.25,.38,.41);
    flesh=mix(vec3(.021,.002,.004),flesh,smoothstep(.06,.39,z+.09*r));
    float blend=oral*(1.-.43*wall);
    float flush=grain(q.xy*3.+q.z*2.+id);
    flesh*=mix(vec3(.91,.59,.58),vec3(1.08,1.12,1.11),smoothstep(.21,.76,flush));
    float collar=smoothstep(-.16,.27,z);
    paint=mix(paint,vec3(.35,.087,.055)*(.48+g),collar*.76);
    relief=mix(relief,.0021*g,collar);
    paint=mix(paint,flesh,max(blend,1.-smoothstep(.225,.38,r)));
    return mix(relief,.0023*g-.00172*ribs+.00028*noise2(q.xy*83.+q.z),blend);
}
vec3 water(vec2 uv){
    float sun=gauss(length(uv-vec2(.78,1.19))*.87);
    return vec3(.004,.016,.024)+vec3(.011,.108,.137)*sun*(.5+grain(uv*2.));
}
vec3 render(vec2 uv){
    vec3 v=normalize(vec3(.12,-.61,1.));
    vec3 right=normalize(cross(vec3(0,0,1),v));
    vec3 up=cross(v,right);
    vec2 st=spin(.32)*uv;
    vec3 p=vec3(-.247,0.,.33)+.876*(right*st.x+up*st.y)+1.08*v;
    vec2 hit;
    float t=0.;
    for(int j=0;j<170;j++){
        hit=field(p);
        if(hit.x<.00019)break;
        float stepD=min(.3,.53*hit.x);
        p-=v*stepD;t+=stepD;
        if(t>2.5)return water(uv);
    }
    if(hit.x>.001)return water(uv);
    vec3 n=normalAt(p);
    vec3 l=normalize(uLightMode==2?vec3(-1.,.14,.08):uLightMode==3?vec3(.24,1.,-.16):vec3(-.62,.34,.92));
    float sh=visibility(p+.003*n,l);
    float ao=.35+.35*sat(field(p+n*.065).x/.052)+.30*sat(field(p+n*.22).x/.17);
    vec3 albedo,tmp;
    float h=heightAt(p,hit.y,albedo);
    vec3 b=normalize(cross(n,abs(n.z)<.85?vec3(0,0,1):vec3(0,1,0)));
    vec3 c=cross(n,b);
    float e=uCamMode==1?.0008:.00155;
    n=normalize(n-b*(heightAt(p+b*e,hit.y,tmp)-h)/e-c*(heightAt(p+c*e,hit.y,tmp)-h)/e);
    float diffuse=sat((dot(n,l)+.24)/1.24);
    vec3 light=vec3(.088,.117,.145)+vec3(1.09,.943,.79)*diffuse*(sh*.83+.17);
    light+=vec3(.107,.029,.022)*(1.-sh)+vec3(.08,.21,.25)*sat(n.y);
    vec3 refl=reflect(-v,n);
    float spec=gauss(length(refl-l)*3.8)*.26+gauss(length(refl-l)*11.)*1.31;
    vec3 color=albedo*light*ao*ao+vec3(spec*sh)*ao;
    color+=vec3(.44,.72,.85)*gauss(length(refl-normalize(vec3(.85,.61,.25)))*5.)*ao;
    return color+vec3(.07,.145,.17)*pow(1.-sat(dot(n,v)),4.)*ao;
}
// ACES fit (Krzysztof Narkowicz).
void main(){
    phase=TAU*fract(uTime/3.);
    vec2 uv=screen();
    float scale=uCamMode==1?.435:1.;
    if(uCamMode==1)uv=uv*scale+vec2(.026,-.217);
    vec2 tap=vec2(.25,.19)*pixel()*scale;
    vec3 x=.5*(render(uv+tap)+render(uv-tap));
    vec3 col=sqrt(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
