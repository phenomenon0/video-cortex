#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-construction-lib-04-tongue-and-groove-boards
// Tongue and groove | oiled oak floorboard profiles.
// WebGL2: draw a full-screen triangle and set uResolution to the framebuffer size.
// ACES filmic fit by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
precision highp float;
precision highp int;
uniform float uTime, uOpen;
uniform int uCamMode, uLightMode;
uniform vec2 uResolution;
out vec4 fragColor;


float px; vec3 centers[4];
float hash(vec2 p){
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.11369,.13787));
    q+=dot(q,q.yzx+19.19);
    return fract((q.x+q.y)*q.z);
}
float noise(vec2 p){
    vec2 i=floor(p), f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float grainNoise(vec2 p){return .58*noise(p)+.29*noise(p*2.13+7.)+.13*noise(p*4.43-3.);}
float slab(float d,float v,float h){
    vec2 q=vec2(d,abs(v)-h);
    return min(max(q.x,q.y),0.)+length(max(q,0.));
}
float rect(vec2 p,vec2 h,float r){
    vec2 q=abs(p)-h+r;
    return length(max(q,0.))+min(max(q.x,q.y),0.)-r;
}

// A unit is 65 mm. Fixed stops on the shoulders; leave room for glue at the root.
float profile(vec2 q){
    float d=rect(q,vec2(.5,.155),.006);
    d=max(d,(abs(q.x)+q.y-.636)*.707107);
    float tenon=rect(q-vec2(.538,-.012),vec2(.080,.048),.012);
    float socket=rect(q-vec2(-.465,-.012),vec2(.096,.051),.005);
    float kerf=rect(vec2(abs(q.x)-.207,q.y+.161),vec2(.063,.025),.011);
    return max(min(d,tenon),-min(socket,kerf));
}
float stock(vec3 q){
    return slab(profile(q.xy)+.002,q.z,1.798)-.002;
}
float scene(vec3 p){
    float d=10.;
    for(int i=0;i<4;i++){
        vec3 q=p-centers[i];
        if(abs(q.x-.059)-.559<d)d=min(d,stock(q));
    }
    return d;
}
vec3 normalAt(vec3 q){
    vec2 k=vec2(1,-1);
    float e=.00049;
    return normalize(k.xyy*stock(q+k.xyy*e)+k.yyx*stock(q+k.yyx*e)
                  +k.yxy*stock(q+k.yxy*e)+k.xxx*stock(q+k.xxx*e));
}
float trace(vec3 ro,vec3 rd,out int id){
    float t=-ro.y/rd.y;
    id=-1;
    vec3 inv=1./rd;
    for(int i=0;i<4;i++){
        vec3 o=ro-centers[i];
        vec3 a=(vec3(-.5,-.155,-1.8)-o)*inv;
        vec3 b=(vec3(.618,.155,1.8)-o)*inv;
        vec3 lo=min(a,b),hi=max(a,b);
        float u=max(lo.x,max(lo.y,lo.z)),end=min(t,min(hi.x,min(hi.y,hi.z)));
        for(int j=0;j<90;j++){
            if(u>end)break;
            float d=stock(o+rd*u);
            if(d<.00012){id=i;t=u;break;}
            u+=d;
        }
    }
    return t;
}
float shadow(vec3 p,vec3 l){
    float t=.004,v=1.;
    for(int i=0;i<60;i++){
        vec3 q=p+l*t;
        if(q.y>.32)break;
        float d=scene(q);
        v=min(v,4.3*d/t);
        if(v<.005)return 0.;
        t+=max(.003,d*.87);
    }
    return smoothstep(0.,1.,v);
}
float sq(float x){return x*x;}
// Slice four different log sections. Pith curvature shapes cathedral arches;
// the young branch deflects fibres and has its own concentric growth.
vec3 oak(vec3 q,vec3 n,int id,out float slope,out float gloss){
    float seed=float(id)*14.63+7.;
    float z=q.z;
    vec2 b=(q.xz-vec2(.081,.44))*vec2(1.,.61);
    float r=length(b)+.009*(noise(b*28.)-.5);
    float bend=id==1?exp(-dot(b,b)*11.):0.;
    vec2 cut=vec2(-.23,-.73);
    if(id==1)cut=vec2(.04,-.59);
    if(id==2)cut=vec2(.74,-.67);
    if(id==3)cut=vec2(-.56,-1.1);
    vec2 s=q.xy-cut;
    s.x+=.085*sin(z*1.3+seed)+.043*z-.32*b.x*bend;
    s.y+=.051*sin(z*1.59+seed*2.)+.019*z+.145*bend;
    float a=atan(s.y,s.x);
    float R=length(s)+.022*(grainNoise(vec2(a*6.+seed,z*.77))-.5);
    float ring=R*23.+1.38*noise(vec2(R*5.,seed))+.39*noise(vec2(R*13.,a*3.+seed))
               +.065*(noise(vec2(a*38.,z*3.))-.5)+.027*(noise(vec2(a*141.,z*7.))-.5);
    float branch=id==1?1.-smoothstep(.055,.086,r):0.;
    float burl=fract(r*39.+.31*noise(b*51.));
    float end=abs(n.z);
    float phase=fract(ring);
    float early=1.-smoothstep(.035,.22,abs(phase-.235));
    early=mix(early,1.-smoothstep(.0,.26,abs(burl-.32)),branch);
    float streak=grainNoise(vec2(ring*4.,z*1.9+seed));
    float ray=grainNoise(vec2(a*76.+.17*noise(s*29.),z*9.+seed+R*3.));
    float fleck=smoothstep(.68,.83,ray);
    vec2 uv=vec2(101.*(s.x*.79+R*(id==2?-.43:.43))+seed,z*6.);
    float thread=noise(uv);
    float fiber=noise(uv*2.27+vec2(0,z*18.));
    float pores=smoothstep(.64,.94,noise(s*213.+seed));
    float pit=mix(smoothstep(.59,.86,fiber),pores,end)*(.33+.67*early);
    float broad=grainNoise(vec2(R*10.+seed,z*.65));
    vec3 base=vec3(.52,.26,.101);
    if(id==1)base=vec3(.395,.167,.057);
    if(id==2)base=vec3(.525,.285,.132);
    if(id==3)base=vec3(.47,.215,.079);
    // Tooth tracks on the end cut run across the vessels.
    float saw=noise(vec2(134.*(q.x-.32*q.y),8.*q.y+seed));
    float dust=noise(s*147.+seed);
    float fiberLight=.44*(thread-.5)+.27*(fiber-.5);
    float value=1.+.49*(broad-.5)+.35*(streak-.5)+fiberLight*(1.-end)
               -(.215+.116*end)*early-.46*pit+.35*fleck-.69*branch
               +end*(.14*(saw-.5)+.29*(dust-.5));
    slope=.105*(thread-.5)+.045*(fiber-.5)-.12*pit;
    gloss=(.75+.65*thread-.39*early-.6*pit)*smoothstep(.12,.154,q.y);
    return base*max(.07,value)*mix(1.,.67,end);
}
vec3 sampleScene(vec2 uv){
    bool macro=uCamMode==1;
    vec3 eye=normalize(macro?vec3(-.24,.34,1.):vec3(-.34,.645,1.));
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    vec3 target=macro?vec3(0,.14,1.46):vec3(.05,.16,0.);
    vec3 ro=target+eye*9.+px*(uv.x*right+uv.y*up);
    vec3 rd=normalize(-eye+.012*(ro-target-eye*9.));
    int id;
    float t=trace(ro,rd,id);
    vec3 p=ro+t*rd,n=vec3(0,1,0),albedo;
    float ao=1.,slope=0.,gloss=0.;
    if(id>=0){
        vec3 q=p-centers[id];
        n=normalAt(q);
        albedo=oak(q,n,id,slope,gloss);
        for(int j=1;j<=4;j++){
            float h=.013*float(j*j);
            ao*=.56+.44*clamp(min(scene(p+h*n),p.y+h*n.y)/h,0.,1.);
        }
    }else{
        float mottling=grainNoise(p.xz*2.)+.42*noise(p.xz*89.);
        albedo=vec3(.031,.047,.063)*(.65+.5*mottling)*exp(-.064*dot(p,p));
        ao=.24+.76*smoothstep(0.,.49,scene(p));
    }
    vec3 l=normalize(vec3(-1.03,1.,.38));
    if(uLightMode==2)l=normalize(vec3(-1.,.22,.18));
    if(uLightMode==3)l=normalize(vec3(.27,.58,-1.));
    float vis=shadow(p+n*.0015,l);
    vec3 m=normalize(n+vec3(slope,0,0));
    float key=max(0.,dot(m,l))*vis;
    vec3 ambient=vec3(.245,.31,.395)*(.62+.38*n.y)+vec3(.18,.104,.059)*max(n.z,0.);
    vec3 col=albedo*(ambient*ao+vec3(1.12,1.,.85)*key*(.33+.67*ao));
    vec3 ref=reflect(rd,m);
    float card=exp(-sq((ref.x-.31+.19*p.x)/.28)-sq((ref.y-.57+.21*p.z)/.32));
    float edge=pow(max(0.,dot(ref,normalize(vec3(-.6,.59,-.54)))),12.);
    col+=ao*(.009+.118*gloss)*(card+.75*edge)*vec3(.84,.93,1.);
    return col;
}
void main(){
    float wave=.5+.5*cos(6.28318530718*fract((uTime-1.35)/3.));
    float g=.405*max(clamp(uOpen,0.,1.),smoothstep(.06,.94,wave));
    float side=.33*max(clamp(uOpen,0.,1.),smoothstep(.16,.99,wave));
    for(int i=0;i<4;i++){
        float k=float(i)-1.5;
        centers[i]=vec3(k+sign(k)*(.5*g+(abs(k)-.5)*side),.155,0.);
    }
    px=max(6.36/uResolution.x,4.44/uResolution.y)*(uCamMode==1?.345:1.);
    vec2 uv=gl_FragCoord.xy-.5*uResolution;
    vec2 j=vec2(.24,.18);
    vec3 c=.5*(sampleScene(uv+j)+sampleScene(uv-j));
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(clamp(c,0.,1.),vec3(1./2.2)),1.);
}
