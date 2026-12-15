#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-ice-lib-01-ribbed-icicle-growth
// Ribbed icicles beneath a snow-covered rock overhang.
// uResolution is the viewport size in pixels. The melt cycle repeats every three seconds.
precision highp float;
precision highp int;
uniform float uTime,uOpen;
uniform int uCamMode,uLightMode;
// ACES fit by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
uniform vec2 uResolution;
out vec4 fragColor;

float hash(vec2 p) {
    vec3 q = fract(p.xyx * vec3(.1031,.11369,.13787));
    q += dot(q,q.yzx+19.19);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f*f*(3.0-2.0*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.0),f.x),f.y);
}

float fbm(vec2 p) {
    mat2 twist = mat2(1.68,1.20,-1.20,1.68);
    float sum = 0.0, amplitude = .53;
    for(int i=0;i<4;i++) {
        sum += amplitude*noise2(p);
        p = twist*p+vec2(3.2,7.1);
        amplitude *= .5;
    }
    return sum;
}
float sq(float x) { return x*x; }
float edgeMask(float d,float pixel) {
    return 1.0-smoothstep(-pixel,pixel,d);
}
float px,clockPhase;
vec3 sun;
float sat(float a){return clamp(a,0.,1.);}
float glow(vec2 v){return exp(-dot(v,v));}
float merge(float a,float b,float w){
    return min(a,b)-.25*w*sq(max(0.,1.-abs(a-b)/w));
}
// Out of focus firs across a sunlit clearing
vec3 wood(vec2 p){
    float a=fbm(p*vec2(2.8,2.)+17.);
    float gap=smoothstep(.34,.65,a+.11*p.y);
    vec3 c=mix(vec3(.013,.037,.056),vec3(.48,.72,.96),gap);
    float light=glow((p-vec2(.55,.02))*vec2(1.5,1.6));
    for(int i=0;i<9;i++){
        float k=float(i);
        float x=(k-4.)*.42+.26*sin(7.87*k)+(.11*sin(k*3.8)-.03)*p.y;
        float d=abs(p.x-x)-.022-.08*hash(vec2(k,1.));
        c=mix(c,vec3(.009,.019,.025),.88*edgeMask(d,.098));
    }
    c+=vec3(1.,.58,.23)*light*(.09+.65*gap);
    for(int i=0;i<3;i++){
        vec2 q=p*(4.+float(i)*2.)+float(i)*13.1;
        vec2 id=floor(q);
        float h=hash(id);
        vec2 v=fract(q)-.24-.52*vec2(hash(id+6.),hash(id+21.));
        c+=vec3(1.,.76,.48)*(.032+.62*light)*smoothstep(.71,.99,h)*edgeMask(length(v)-(.13+.13*hash(id+1.)),.096);
    }
    return .58*c*(.52+.48*gap)+vec3(.009,.017,.028);
}
vec3 radiance(vec3 d,vec2 p){
    vec2 q=d.xy+vec2(.32*d.z,0.)+.19*p;
    float fir=fbm(q*vec2(7.,2.2));
    float sky=smoothstep(.04,.13,d.y+.72*(fir-.5));
    float snow=1.-smoothstep(-.52,-.24,d.y+.4*(fir-.5));
    vec3 c=mix(vec3(.006,.016,.025),vec3(.86,1.22,1.63),sky);
    c+=snow*vec3(.51,.73,.87);
    c*=.13+.87*smoothstep(.26,.58,noise2(q*vec2(16.,3.)));
    c+=vec3(1.,.72,.42)*6.*pow(max(dot(d,sun),0.),33.);
    return c;
}
float axis(float y,float seed){
    return .033*sin(seed)*y+.013*sin(y*6.+seed)*smoothstep(.0,.8,y);
}
// Cross sections are measured upwards from the frozen lip.
float widthAt(float y,float len,float r,float s,float u){
    float h=sat(y/len);
    float w=.011+r*(pow(h,.79+.16*sin(s))+.69*exp(11.*(h-1.)));
    float f=noise2(vec2(6.*y,s));
    float warp=.65*u*sin(s+4.*y)+.72*sqrt(max(0.,1.-u*u));
    float a=y*(57.+9.*cos(4.*s))+s*11.+1.7*sin(y*5.+s)+2.*f+warp;
    float ripple=(sin(a)+.26*sin(2.*a-.9))*(.012+.054*f);
    float flow=noise2(vec2(u*5.+s,y*3.));
    return w*(1.+smoothstep(.04,.32,y)*(ripple+.19*(flow-.5)+.17*(f-.5)));
}
vec2 section(vec2 p,float len,float r,float s,float u,float wet,float phase){
    float y=p.y;
    float w=widthAt(max(y,0.),len,r,s,u);
    float d=length(vec2(p.x-axis(max(y,0.),s),min(y,0.)))-w;
    if(wet>0. && y<.05){
        float age=min(1.,phase/.78);
        float rad=.034*pow(max(age,.001),.3333);
        float fall=35.*sq(max(0.,phase-.78));
        float center=rad*(.37+.91*age)+fall;
        float drop=length(vec2(p.x,y+center))-rad;
        d=merge(d,drop,.021*smoothstep(.0,.022,rad)*(1.-smoothstep(0.,.011,fall))+.0001);
        w=mix(w,rad,smoothstep(-.012,.012,d-drop+.003));
    }
    return vec2(d,w);
}
float depthAt(vec2 p,float len,float r,float s,float u,float wet,float phase){
    vec2 v=section(p,len,r,s,u,wet,phase);
    return sqrt(max(0.,-v.x*(2.*v.y+v.x)));
}
vec3 column(vec3 bg,vec2 P,float x,float tip,float r,float s,float wet,float root){
    vec2 p=P-vec2(x,tip);
    if(abs(p.x)>r*1.95+.06 || (p.y<-.022 && wet==0.))return bg;
    float len=.83-tip;
    float phase=fract(clockPhase+wet);
    float dx=p.x-axis(max(p.y,0.),s);
    float u=clamp(dx/widthAt(max(p.y,0.),len,r,s,0.),-.999,.999);
    vec2 v=section(p,len,r,s,u,wet,phase);
    if(v.x>px)return bg;
    float z=sqrt(max(.0000001,-v.x*(2.*v.y+v.x)));
    vec2 e=vec2(.0013,0);
    float slope=(depthAt(p-e.yx,len,r,s,u,wet,phase)-depthAt(p+e.yx,len,r,s,u,wet,phase))/(2.*e.x);

    float m=smoothstep(.01,.12,p.y);
    float channel=dx+.006*sin(p.y*13.+s)+.003*sin(39.*p.y+s);
    float flute=noise2(vec2(channel*94.,p.y*6.+s))-.5;
    float grain=noise2(vec2(dx*190.,p.y*38.+s))-.5;
    // A thin moving lens follows the downhill channel before each release.
    float film=0.;
    if(wet>0.){
        float run=fract(phase+.23);
        float along=(p.y-len*(1.-run*run));
        float across=channel-.29*v.y*sin(s);
        film=glow(vec2(across/.017,along/.086))*smoothstep(.0,.17,run)*(1.-smoothstep(.92,1.,run));
        flute+=film*across*135.;
        slope+=film*along*6.;
    }
    vec3 n=normalize(vec3(dx/z+m*(.37*flute+.128*grain),slope+m*.065*grain,1.));
    vec3 view=vec3(0.,0.,-1.);
    vec3 rd=reflect(view,n);
    vec3 inside=refract(view,n,.763);
    vec3 back=normalize(vec3(dx/v.y+inside.x*1.45,-.41*n.y,-max(.12,n.z)));
    // For a hanging bead the second interface is the opposite sphere hit.
    float bead=wet>0.?1.-smoothstep(-.025,-.005,p.y):0.;
    back=normalize(mix(back,reflect(n,inside),bead));
    vec3 ray=refract(inside,-back,1.31);
    float tir=1.-smoothstep(.648,.78,dot(inside,back));
    vec3 exitLight=radiance(ray,P);
    vec3 transmitted=mix(wood(P+ray.xy*1.84),exitLight,.58);
    transmitted=mix(transmitted,radiance(reflect(inside,back),P)*.57,tir);
    float F=.018+.93*pow(1.-n.z,4.);
    float occlusion=.14+.86*smoothstep(-.02,.27,root-P.y);
    vec3 c=transmitted*exp(-z*vec3(3.,1.1,.46));
    c=mix(c,radiance(rd,P),F)+vec3(.014,.04,.056)*z;
    float key=pow(max(dot(rd,sun),0.),220.);
    c+=vec3(1.,.82,.59)*key*5.;
    c+=vec3(.58,.86,1.)*.66*exp(-sq((rd.x+.92)/.062))*smoothstep(-.6,.35,rd.z);
    // Air trails caught between successive layers of ice.
    vec2 b=vec2(channel*153.,p.y*117.)+s;
    vec2 id=floor(b);
    vec2 off=fract(b)-.23-.54*vec2(hash(id),hash(id+5.));
    float core=exp(-sq((dx+.012*sin(p.y*6.))/.032));
    float trail=noise2(vec2(channel*72.,p.y*9.+s));
    float air=glow(off*(4.+5.*hash(id+18.)))*smoothstep(.94-.37*core,1.,hash(id+9.))*smoothstep(.23,.72,trail);
    c+=m*vec3(.55,.86,1.)*(1.35*air+core*trail*(.09+.22*grain+.14*flute)+.18*film);
    float hoar=(1.-smoothstep(.0,.19+.14*flute,root-P.y))*smoothstep(.26,.81,fbm(P*vec2(55.,34.))+.18*grain);
    c=mix(c*occlusion,vec3(.28,.43,.56),.76*hoar);
    return mix(bg,c,edgeMask(v.x,.68*px));
}
float ledge(float x){
    return .71+.056*sin(3.*x)+.21*(fbm(vec2(x*5.,2.7))-.5)+.018*(noise2(vec2(x*90.,1.))-.5);
}
// Secondary drainage on the far edge of the ledge, outside the focal plane.
vec3 farIce(vec3 bg,vec2 p,float x,float tip,float w){
    float h=p.y-tip;
    float rad=w*sat(h/(.76-tip))*(1.+.083*sin(48.*h))+.005;
    float u=(p.x-x-.022*h)/max(.028,rad);
    float mask=edgeMask(max(abs(p.x-x-.022*h)-rad,-h),.033);
    vec3 lit=vec3(.24,.39,.48)*(.29+.34*sin(5.*u+h*2.)+.73*sq(u));
    return mix(bg,lit,.46*mask*smoothstep(-.035,.21,h));
}
vec3 render(vec2 p){
    float root=ledge(p.x);
    float h=p.y-root;
    vec3 c=wood(p);
    if(h<px){
        c=farIce(c,p,-1.039,-.16,.104);
        c=farIce(c,p,-.91,.16,.047);
        c=farIce(c,p,.73,.03,.09);
        c=farIce(c,p,.83,.27,.056);
        c=column(c,p,-1.18,.12,.092,4.,0.,root);
        c=column(c,p,-.77,-.33,.119,2.4,.54,root);
        c=column(c,p,-.59,.34,.057,1.2,0.,root);
        c=column(c,p,-.27,-.78,.205,3.8,.31,root);
        c=column(c,p,.067,-.06,.093,6.1,0.,root);
        c=column(c,p,.24,.29,.057,8.,0.,root);
        c=column(c,p,.54,-.51,.138,1.2,.93,root);
        c=column(c,p,1.03,-.21,.159,4.2,.12,root);
        c=column(c,p,1.23,.21,.066,5.8,0.,root);
    }
    if(h>-px){
        float f=fbm(p*vec2(16.,37.));
        float a=noise2(p*310.);
        float snow=p.y-.802-.058*sin(3.*p.x)-.139*(fbm(vec2(p.x*4.,7.))-.5)+.035*(f-.5)+.012*(a-.5);
        float fracture=fbm(vec2(p.x*24.,(p.y-.18*p.x)*96.)+f*2.);
        vec3 stone=mix(vec3(.009,.012,.017),vec3(.22,.162,.095),smoothstep(.29,.83,.56*f+.44*fracture+.16*(a-.5))*(.35+.65*smoothstep(.0,.034,h)));
        stone*=.58+1.4*smoothstep(.16,.81,fracture)*smoothstep(.0,.05,snow*-.95);
        vec3 cap=mix(vec3(.13,.23,.36),vec3(1.1,1.23,1.33),smoothstep(.0,.084,snow+.048*(f-.5)));
        c=mix(c,mix(stone,cap*(.65+.23*a+.29*(fracture-.5)+.27*(fbm(p*18.)-.5)),smoothstep(-.008,.009,snow)),smoothstep(-px,px,h));
    }
    return max(c,vec3(.003));
}
void main(){
    clockPhase=fract(uTime/3.);
    sun=normalize(uLightMode==2?vec3(-1.,.08,.14):uLightMode==3?vec3(.34,.21,-1.):vec3(.86,.45,.38));
    px=2./max(1.,min(uResolution.x,uResolution.y))*(uCamMode==1?.46:1.);
    vec2 p=(gl_FragCoord.xy-uResolution*.5)*px+(uCamMode==1?vec2(-.22,-.53):vec2(0.));
    vec2 j=px*vec2(.375,.125);
    vec3 c=.25*(render(p+j)+render(p-j)+render(p+vec2(j.y,-j.x))+render(p-vec2(j.y,-j.x)));
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
