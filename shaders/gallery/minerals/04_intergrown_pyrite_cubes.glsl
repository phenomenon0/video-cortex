#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-minerals-lib-04-intergrown-pyrite-cubes
// Intergrown pyrite cubes
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform int uLightMode, uCamMode;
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
float pixel() { return 2./min(uResolution.x,uResolution.y); }
float inside(float d,float w) { return 1.-smoothstep(-w,w,d); }

// Intersect the viewing line (x,y,z) with n·point <= offset.
// Upper and lower bounds on z retain the nearest visible facet.
void clipPlane(vec2 xy,vec3 n,float offset,inout float top,inout float bottom,inout vec3 face) {
    float room=offset-dot(xy,n.xy);
    if(abs(n.z)<.00001) { if(room<0.) bottom=10000.; }
    else if(n.z>0.) {
        float z=room/n.z;
        if(z<top) {top=z;face=n;}
    } else bottom=max(bottom,room/n.z);
}

mat3 crystalBasis(float spin,float tilt,float roll) {
    vec3 x=vec3(cos(spin),sin(spin),0.);
    vec3 y=vec3(-sin(spin),cos(spin),0.)*cos(tilt)+vec3(0,0,sin(tilt));
    vec3 z=cross(x,y);
    return mat3(x*cos(roll)+z*sin(roll),y,z*cos(roll)-x*sin(roll));
}
const int COUNT=43;
void cube(int i,out vec3 c,out float h,out mat3 b){
    float k=float(i),a=randCell(vec2(k,12)),d=randCell(vec2(k,8));
    b=crystalBasis(.30,.46,-.52);
    if(i==0){c=vec3(-.29,.19,.254);h=.345;}
    else if(i==1){c=vec3(.319,.016,.241);h=.264;b=crystalBasis(-.41,.64,.49);}
    else if(i==2){c=vec3(.137,.324,.17);h=.184;}
    else if(i==3){c=vec3(-.10,-.211,.31);h=.157;b=crystalBasis(.21,.35,-.59);}
    else if(i==4){c=vec3(.653,-.115,.141);h=.149;b=crystalBasis(-.39,.62,.49);}
    else if(i==5){c=vec3(-.666,-.04,.115);h=.144;b=crystalBasis(-.52,.32,.4);}
    // Intermediate overgrowth ties the five smaller colonies to the crown.
    else if(i==38){c=vec3(-.55,-.19,.126);h=.151;b=crystalBasis(.52,.32,-.4);}
    else if(i==39){c=vec3(.39,-.274,.176);h=.132;b=crystalBasis(-.38,.59,.49);}
    else if(i==40){c=vec3(.681,.068,.119);h=.102;b=crystalBasis(.28,.63,-.52);}
    else if(i==41){c=vec3(.024,-.292,.165);h=.104;b=crystalBasis(.21,.35,-.59);}
    else if(i==42){c=vec3(-.607,-.134,.139);h=.091;b=crystalBasis(-.52,.32,.4);}
    else {
        int group=i%5;
        vec3 root=group==0?vec3(-.55,-.25,.136):group==1?vec3(.34,-.31,.146):
            group==2?vec3(.71,.055,.094):group==3?vec3(-.74,-.122,.082):vec3(.08,-.36,.123);
        h=.027+.078*a*a;
        c=root+vec3(.29*(d-.5),.18*(randCell(vec2(k,5))-.5),.58*h);
        b=crystalBasis(.72-1.41*d,.26+.51*a,.34+.52*d);
    }
}
float sq(float x){return x*x;}
float vmax(vec3 x){return max(x.x,max(x.y,x.z));}
float vmin(vec3 x){return min(x.x,min(x.y,x.z));}
vec3 lamp;
vec3 sky(vec3 r,vec3 p,float blur){
    vec3 w=normalize(r+.83*p);
    vec3 key=normalize(lamp);
    vec3 side=normalize(cross(key,vec3(0,1,0)));
    float u=dot(w,side),v=dot(w,cross(side,key));
    float l=exp(-sq(u/(.21+blur))-sq(v/.73))*smoothstep(.0,.56,dot(w,key));
    float rim=exp(-sq((w.y-.58-.27*w.x)/(.087+blur)))*smoothstep(-.6,.3,w.x);
    vec3 skyColor=mix(vec3(.025,.022,.024),vec3(.35,.434,.58),smoothstep(-.47,.95,w.y));
    skyColor*=.22+.78*smoothstep(-.65,.31,w.z+.41*w.x);
    skyColor+=vec3(.62,.73,1.)*rim*1.9;
    skyColor+=vec3(1.25,1.09,.79)*exp(-sq((w.x-.72+.32*w.y)/(.16+blur)));
    return skyColor+vec3(2.48,2.38,2.18)*l;
}
// Both the reflected ray and the diffuse lamp see the same oriented boxes.
vec3 surroundings(vec3 p,vec3 r,vec3 env,int id,out float vis,out float ao){
    vis=1.;ao=1.;
    float best=2.,coverage=0.;
    vec3 bounce=env;
    for(int i=0;i<COUNT;i++){
        if(i==id)continue;
        vec3 c;float h;mat3 b;cube(i,c,h,b);
        vec3 o=(p-c)*b;
        float dist=length(max(abs(o)-h,0.));
        ao*=1.-.55*exp(-dist/(.38*h));
        vec3 d=lamp*b;
        vec3 a=-o/(d+.000001),e=h/abs(d+.000001);
        float t=max(0.,vmax(a-e)),f=vmin(a+e);
        vis=min(vis,1.-smoothstep(-.16*t-.002,.25*t+.003,f-t));
        if(id<0)continue;
        d=r*b;
        a=-o/(d+.000001);e=h/abs(d+.000001);
        t=vmax(a-e);f=vmin(a+e);
        float width=.004+.21*max(0.,t);
        float weight=smoothstep(-width,width,f-t)*smoothstep(-.005,.005,f);
        if(t>0. && weight>0. && t<best && weight>coverage*.5){
            coverage=weight;
            best=t;
            vec3 n=b*(-sign(d)*step(vec3(t),a-e));
            bounce=vec3(.54,.437,.287)*(.043+.27*sky(reflect(r,n),p+t*r,.17));
        }
    }
    return mix(env,bounce,coverage*(1.-smoothstep(.34,1.25,best)));
}
float rock(vec2 p){
    vec2 q=rot(-.29)*p*vec2(8.,15.);
    q+=.46*vec2(stone(p*11.),stone(p*13.+9.));
    vec2 cell=floor(q);
    float first=8.,second=8.,flake=0.;
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 id=cell+vec2(i,j);
        vec2 v=q-id-.15-.7*vec2(randCell(id),randCell(id+32.));
        float d=dot(v,v);
        if(d<first){second=first;first=d;flake=randCell(id+5.);}
        else second=min(second,d);
    }
    float joint=.39*flake+.28*min(.8,second-first)+.14*abs(field(q*3.)-.5);
    return .19*joint+.083*stone(q*2.2)+.036*stone(q*8.)+.012*field(p*326.);
}
vec3 study(vec2 p){
    float z=-2.,size=0.;vec3 n=vec3(0),local=n;mat3 axes=mat3(1);
    int id=-1;
    for(int i=0;i<COUNT;i++){
        vec3 c;float h;mat3 b;cube(i,c,h,b);
        vec2 xy=p-c.xy;
        if(dot(xy,xy)>3.*h*h)continue;
        float hi=3.,lo=-3.;vec3 face=vec3(0);
        for(int j=0;j<3;j++){
            clipPlane(xy,b[j],h,hi,lo,face);clipPlane(xy,-b[j],h,hi,lo,face);
        }
        if(hi<lo||hi+c.z<z)continue;
        float cut=.013+.022*randCell(vec2(i,4));
        for(int j=0;j<3;j++)for(int a=0;a<4;a++){
            vec3 bevel=b[j]*(a<2?1.:-1.)+b[(j+1)%3]*(a%2==0?1.:-1.);
            clipPlane(xy,bevel,(2.-cut)*h,hi,lo,face);
        }
        if(hi<lo||hi+c.z<z)continue;
        id=i;size=h;z=hi+c.z;n=normalize(face);axes=b;local=vec3(xy,hi)*b;
    }
    vec2 bed=rot(-.07)*(p+vec2(.01,.16))/vec2(.967,.505);
    float coarse=stone(p*6.),grain=stone(p*54.);
    float edge=length(bed)+.30*(coarse-.5)+.039*(grain-.5)+.125*(field(p*13.)-.5);
    float height=rock(p);
    float base=-.235+.402*sqrt(max(0.,1.-edge*edge))+.21*(coarse-.5)+height-.11-.098*bed.y;
    float vis,ao;
    if(edge<1. && base>z){
        vec2 e=vec2(.0019,0);
        vec3 normal=normalize(vec3(rock(p-e.xy)-rock(p+e.xy),rock(p-e.yx)-rock(p+e.yx),.009)+vec3(bed*.007,0));
        vec3 unused=surroundings(vec3(p,base),normal,vec3(0),-1,vis,ao);
        float key=max(0.,dot(normal,lamp));
        vec3 clay=mix(vec3(.096,.091,.085),vec3(.55,.47,.367),smoothstep(.22,.83,coarse*.34+grain*.35+height*2.7));
        float fill=max(0.,dot(normal,normalize(vec3(.68,.37,.51))));
        clay=mix(clay,vec3(.19,.204,.219),.4);
        return clay*(.098+vec3(.19,.235,.273)*fill+.69*key*vis)*(.36+.64*ao)
            *(.16+.91*smoothstep(.055,.19,height))*(1.-.74*smoothstep(.59,1.,edge));
    }
    if(id<0){
        float dark=smoothstep(.87,1.48,length(bed+vec2(-.05,.12)));
        return vec3(.036,.05,.064)*(.17+.83*dark)*(.28+.89*exp(-.78*dot(p+.39,p+.39)));
    }
    vec3 P=vec3(p,z),face=abs(n*axes);
    int j=face.x>.85?0:face.y>.85?1:2;
    vec3 tangent=axes[(j+1)%3],bitangent=axes[(j+2)%3];
    vec2 uv=vec2(local[(j+1)%3],local[(j+2)%3]);
    float gap=size-max(abs(uv.x),abs(uv.y));
    uv+=vec2(float(id)*1.72,float(j)*.86);
    float stain=stone(uv*29.);
    float patchiness=stone(uv*12.);
    float line=(field(uv*vec2(314.,9.))-.5)*(.38+1.18*patchiness);
    float fine=field(uv*vec2(473.,28.))-.5;
    float stepEdge=smoothstep(.62,.82,field(uv*vec2(120.,13.)))*smoothstep(.44,.68,patchiness);
    float furrow=field(uv*vec2(83.,10.))-.5;
    float pit=smoothstep(.73,.87,stain+.23*(field(uv*238.)-.5));
    float wear=smoothstep(.59,.94,stain)+.37*exp(-max(gap,0.)*88.);
    // Interrupted growth steps, locally etched along the outer margin.
    vec2 terrace=abs(uv-vec2(float(id)*1.72,float(j)*.86)+vec2(.027,-.052));
    float radial=max(terrace.x,terrace.y);
    float band=field(vec2(radial*169.,patchiness*3.));
    float etch=smoothstep(.47,.65,patchiness)*smoothstep(.52,.86,band);
    float broken=smoothstep(.51,.76,stain+fine*.14)*exp(-max(0.,gap)*30.);
    float tilt=.075*etch+.24*broken+.122*line+.054*furrow+.047*fine+.09*stepEdge+.041*(stone(uv*9.)-.5);
    vec3 ns=normalize(n+tangent*tilt+bitangent*(.018+.16*wear)*(field(uv*163.)-.5));
    vec3 r=reflect(vec3(0,0,-1),ns);
    vec3 reflected=surroundings(P,normalize(mix(reflect(vec3(0,0,-1),n),r,.11)),sky(r,P,.038+.12*wear),id,vis,ao);
    vec3 metal=mix(vec3(.79,.61,.337),vec3(.28,.14,.059),min(1.,wear*.64));
    float contact=edge<1.?smoothstep(.0,.09,z-base):1.;
    return max(vec3(.0016),metal*(reflected+.026+.052*vis*max(0.,dot(n,lamp)))*(.32+.68*ao)*(.25+.75*contact)
        *(1.+.26*line+.12*furrow-.62*pit+.14*fine-.36*stepEdge-.22*etch-.32*broken));
}
// ACES filmic fit by Krzysztof Narkowicz
vec3 expose(vec3 c){return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));}
void main(){
    float phase=TAU*fract(uTime/3.);
    lamp=normalize(vec3(-.54+.92*cos(phase),.31+.85*sin(phase),.71));
    if(uLightMode==2)lamp=normalize(vec3(-1,.18,.12));
    if(uLightMode==3)lamp=normalize(vec3(.25,1,-.46));
    float scale=max(2.36/uResolution.x,1.78/uResolution.y)*(uCamMode==1?.42:1.);
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*scale+(uCamMode==1?vec2(-.09,.068):vec2(0,.02));
    vec2 off=vec2(.27,-.19)*scale;
    vec3 rgb=.5*(expose(study(p+off))+expose(study(p-off)));
    if(uLightMode==1)rgb=vec3(dot(rgb,vec3(.2126,.7152,.0722)));
    fragColor=vec4(rgb,1);
}
