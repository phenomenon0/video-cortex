#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-construction-lib-15-glass-curtain-wall
// Blue hour | two captured curtain-wall elevations meet at a glazed corner.
// WebGL2: draw a fullscreen triangle. Set uResolution to the viewport in pixels.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform int uCamMode;
uniform int uLightMode;
out vec4 fragColor;
const float TAU=6.28318531;
vec2 screen(){return (gl_FragCoord.xy-.5*uResolution)/max(1.,min(uResolution.x,uResolution.y));}
float rnd(vec2 id){
    uvec2 p=uvec2(ivec2(floor(id)));
    uint v=p.x*1597334677u ^ p.y*3812015801u ^ 1013904223u;
    v=(v^(v>>16u))*2246822519u;
    return float(v^(v>>13u))*(1./4294967296.);
}
float noiseAt(vec2 p){
    vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
    return mix(mix(rnd(i),rnd(i+vec2(1,0)),f.x),mix(rnd(i+vec2(0,1)),rnd(i+1.),f.x),f.y);
}
float fb(vec2 p){
    mat2 m=mat2(1.74,1.01,-1.01,1.74);
    return .55*noiseAt(p)+.27*noiseAt(m*p+11.)+.13*noiseAt(m*m*p-7.)+.05*noiseAt(m*m*m*p+29.);
}
float sq(float a){return a*a;}
// All distances in metres. The two glazed half-planes extend towards -X and -Z.
const float bay=1.55, storey=3.45, roof=10.35;
float px;
float band(float x,float h,float w){return 1.-smoothstep(h-w,h+w,abs(x));}
float center(float x,float period){return mod(x+.5*period,period)-.5*period;}
vec3 sky(vec3 d){
    float h=max(d.y,0.);
    float sun=dot(d,normalize(vec3(-.82,.12,.58)));
    if(uLightMode==2)sun=dot(d,normalize(vec3(.71,.17,-.72)));
    if(uLightMode==3)sun=dot(d,normalize(vec3(-.64,.47,-.76)));
    float glow=exp(6.*(sun-1.));
    vec3 c=mix(vec3(1.68,.59,.32),vec3(.055,.157,.33),smoothstep(.0,.42,h));
    c=mix(c,vec3(.018,.065,.16),smoothstep(.25,.8,h));
    vec2 p=d.xz/(h+.105)*vec2(1.55,3.7);
    float f=fb(p+1.6*fb(p*.43))+ .17*fb(p*4.);
    float cloud=smoothstep(.54,.85,f)*smoothstep(.02,.25,h);
    c=mix(c,vec3(.32,.26,.315)+glow*vec3(1.8,.61,.14),cloud*.72);
    return c+vec3(1.,.47,.19)*(glow*.7+3.*exp(90.*(sun-1.)));
}
// Two rows of towers on distant cylindrical shells, with separate plant rooms.
vec3 city(vec3 p,vec3 d){
    vec3 c=sky(d);
    for(int k=0;k<2;k++){
        float dist=k==0?470.:212.;
        vec3 q=p+d*(dist/length(d.xz));
        float a=atan(q.z,q.x);
        float count=k==0?79.:40.;
        float u=a*count/TAU+8.27;
        float i=floor(u)+73.*float(k);
        float r=rnd(vec2(i,52)),s=rnd(vec2(i,9));
        float x=fract(u)-.5;
        float h=(k==0? .036+.147*r : -.086+.23*r)*dist;
        float width=.31+.17*s;
        float top=h+2.7*x*(s-.5);
        float y=q.y-top;
        float aa=px*dist*1.15;
        float edge=max((abs(x)-width)*dist*TAU/count,y);
        edge=min(edge,max((abs(x-.08)-.16)*dist*TAU/count,y-3.7*r));
        if(s>.63)edge=min(edge,max(abs(x+.1)*dist*TAU/count-.21,y-9.));
        if(edge>aa)continue;
        float cut=.35*s-.16;
        float flank=step(cut,x);
        vec2 grid=vec2((x+width)*(15.+floor(8.*r)), -y/3.48);
        vec2 id=floor(grid);
        vec2 b=abs(fract(grid)-.5);
        float w=aa/1.65;
        float win=band(b.x,.33,w)*band(b.y,.285,w*.55)*step(0.,grid.y);
        float lit=smoothstep(.79,.98,rnd(id+vec2(i*14.,33.))+ .13*rnd(vec2(i,id.y)));
        vec3 tower=mix(vec3(.027,.055,.093),vec3(.083,.142,.18),flank);
        tower*=.62+.65*s+.3*x;
        tower+=win*(vec3(1.24,.63,.21)*lit-.38*tower);
        float fin=band(b.x-.5,.062,w);
        float sill=band(b.y-.38,.052,w*.55);
        tower+=vec3(.054,.069,.074)*(fin*(.4+.6*s)+sill*r);
        tower*=.76+.24*rnd(vec2(id.y,i))+.19*flank;
        tower+=vec3(.14,.18,.21)*band(y,.33,aa);
        c=mix(c,tower+(k==0?vec3(.117,.127,.17):vec3(.012,.02,.035)),1.-smoothstep(-aa,aa,edge));
    }
    return c;
}
vec3 office(vec3 p,vec3 d,float fy,float w){
    // intersect the ceiling and two perpendicular walls of the service core
    float tc=(fy+2.65-p.y)/max(.0001,d.y);
    float tw=max((-6.2-p.x)/min(-.001,d.x),(-6.2-p.z)/min(-.001,d.z));
    vec3 q=p+d*min(tc,tw);
    float section=-min(q.x,q.z)/4.65;
    float zone=mix(rnd(vec2(floor(section),fy+1.)),rnd(vec2(floor(section)+1.,fy+1.)),smoothstep(.66,1.,fract(section)));
    float on=.045+.955*smoothstep(.39,.76,zone);
    vec3 warm=mix(vec3(1.,.49,.19),vec3(1.,.78,.53),zone*.68);
    vec3 c=warm*on*(.52+.48*exp(-.18*min(tw,tc)));
    if(tc<tw){
        float rail=center(q.z+.775,1.55);
        float l=center(q.x+1.55,3.1);
        float blur=min(.18,w*tc/max(.3,2.65-p.y+fy)+.012);
        vec2 pillar=abs(mod(q.xz+.775+3.1,6.2)-3.1);
        float clearance=max(pillar.x,pillar.y);
        float strip=smoothstep(.245,.30,clearance)*band(rail,.046,blur)*band(l,1.19,blur);
        c*=.48+.27*exp(-sq(rail/.49))-.16*band(center(q.x,.775),.012,blur);
        c*=.42+.58*smoothstep(.22,.78,clearance);
        c+=warm*on*(strip*6.8+.56*exp(-sq(rail/.18))*band(l,1.22,.15));
    }else{
        float x=min(q.x,q.z);
        c*=.42+.26*cos(x*2.)-.18*band(center(x,1.55),.045,.03);
        c*=.35+.65*smoothstep(.02,.73,fy+2.65-q.y);
    }
    // square perimeter columns continue from slab to slab
    for(int k=0;k<2;k++){
        vec2 o=k==0?p.xz:p.zx,v=k==0?d.xz:d.zx;
        float xc=-.775+6.2*floor((o.x+v.x*((-.775-o.y)/v.y)+.775)/6.2+.5);
        vec2 a=(vec2(xc,-.775)+.23-o)/v;
        vec2 b=(vec2(xc,-.775)-.23-o)/v;
        float t=max(a.x,a.y);

        if((k==0 || xc<-1.) && t>0. && t<min(tw,tc) && t<min(b.x,b.y))
            c=warm*(.052+.19*step(a.x,a.y))*(.45+.55*on)*(.35+.65*smoothstep(.0,.35,fy+2.65-p.y-d.y*t));
    }
    return c;
}
vec3 draw(vec2 uv,float a){
    float angle=.674+.145*sin(a);
    vec3 ro=vec3(15.7*sin(angle),4.31+.56*cos(a),15.7*cos(angle));
    vec3 aim=uCamMode==1?vec3(-.42,7.01,0.):vec3(-.87,6.78,0.);
    vec3 f=normalize(aim-ro),r=normalize(cross(f,vec3(0,1,0)));
    vec3 d=normalize(f+(uCamMode==1?.287:.702)*(r*uv.x+cross(r,f)*uv.y));
    vec2 t=(.087-ro.xz)/d.xz;
    bool side=t.x>t.y;
    vec3 n=side?vec3(1,0,0):vec3(0,0,1);
    vec3 axis=side?vec3(0,0,1):vec3(1,0,0);
    vec3 p=ro+d*(-dot(n,ro)/dot(n,d));
    vec2 slope=vec2(dot(d,axis),d.y)/dot(d,n);
    vec2 b=vec2(dot(p,axis),p.y);
    float w=px*max(t.x,t.y);
    vec2 front=b+slope*.087;
    vec3 metal=side?vec3(.055,.091,.144):vec3(.31,.255,.224);
    metal*=.74+.5*smoothstep(0.,.62,d.y);
    float cap=front.y-roof;
    if(cap>0.)return sky(d);
    if(cap>-.165)return metal*(.52+.65*smoothstep(-.14,-.02,cap)+1.6*band(cap+.016,.007,w)-.36*band(cap+.14,.011,w));
    if(b.y>roof-.165)return metal*.18;
    float x=center(front.x,bay);
    float jamb=front.x>-.06?.087:.04;
    float joint=front.x>-.06?-1.:abs(x)-jamb;
    // The corner box and the slimmer field caps share a folded lip.
    float splice=band(center(front.y+.38,storey),.005,w*.65);
    metal*=1.-.64*splice;
    if(joint<0.)return metal*(.73+.32*smoothstep(-jamb,jamb,x)+1.9*band(x+(front.x>-.06?.06:jamb)-.004,.004,w)-.45*band(x-jamb+.006,.006,w));
    float y=center(b.y+.048*slope.y,storey);
    float y2=center(b.y+.048*slope.y+.80,storey);
    y=abs(y)<abs(y2)?y:y2;
    float back=center(b.x,bay);
    if(x>.04 && x-.087*slope.x<=.04)
        return mix(vec3(.015,.026,.041),metal*.48,smoothstep(.0,.04,x-.087*slope.x));
    if(abs(y)<.036)return metal*(.72+1.75*band(y-.029,.006,w)-.48*band(y+.026,.006,w));
    if(abs(y)<.036+abs(.048*slope.y) && y*slope.y>0.)return metal*.19;
    float fy=floor(b.y/storey)*storey;
    float level=b.y-fy;
    float edge=min(abs(back)-.04,min(abs(center(level,storey)),abs(level-2.65))-.036);
    if(edge<.011)return vec3(.012,.018,.021);
    bool opaque=level>2.65;
    vec2 id=vec2(floor(b.x/bay),fy+float(side)*31.);
    float seed=rnd(id);
    vec2 st=vec2(fract(b.x/bay),opaque?(level-2.65)/.8:level/2.65);
    vec2 bow=sin(TAU*st)*(.0005+.0014*seed)*(opaque?.32:1.)*sin(3.141593*st.yx)+.003*(seed-.5);
    vec3 reflected=reflect(d,normalize(n+axis*bow.x+vec3(0,bow.y,0)));
    vec3 env=city(p,reflected);
    vec3 inside=opaque?vec3(.016,.045,.062):office(p,d,fy,w);
    float fres=.23+.68*pow(max(0.,1.+dot(n,d)),4.);
    // Interior return of the pressure plate blocks the view at oblique angles.

    if(back>.04 && back<.04+.135*slope.x)inside*=.12;
    if(level>2.65-.135*abs(slope.y) && !opaque)inside*=.18;
    vec3 c=env*vec3(.44,.78,1.)*fres*(.85+.3*seed)+inside*vec3(.87,.93,.85)*(.36-.36*fres);
    if(opaque)c*=.54;
    return c*(.59+.41*smoothstep(.01,.081,edge));
}
// Narkowicz ACES approximation
void main(){
    vec2 res=max(uResolution,vec2(1.));
    float a=TAU*fract(uTime/3.);
    px=(uCamMode==1?.287:.702)/res.y;
    vec3 col=vec3(0);
    for(int i=0;i<4;i++){
        vec2 off=vec2(i%2,i/2)*.5-.25;
        col+=.25*draw((gl_FragCoord.xy+off-.5*res)/res.y,a);
    }
    col=(col*(2.51*col+.03))/(col*(2.43*col+.59)+.14);
    col=pow(clamp(col,0.,1.),vec3(.45455));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
