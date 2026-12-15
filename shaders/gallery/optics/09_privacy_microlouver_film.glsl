#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-optics-lib-09-privacy-microlouver-film
// Privacy microlouver film
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;
uniform int uCamMode;
uniform int uLightMode;
const float PI=3.14159265,TAU=6.28318531;
const float glass=.107, thick=.020, R=1.16, hinge=-.19, pitch=.009;
float px;
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
float gauss(float t){return exp(-t*t);}
float box(vec2 p, vec2 b,float r){
    vec2 v=abs(p)-b+r;
    return length(max(v,0.))+min(max(v.x,v.y),0.)-r;
}
float edge(vec2 p){return box(p,vec2(1.2,.75),.105);}
float body(vec3 p){
    float d=edge(p.xz);
    return min(box(vec2(d+.5,p.y-.048),vec2(.5,.048),.017),
               box(vec2(d+.5,p.y-.098),vec2(.485,.009),.006));
}
vec3 normal(vec3 p){
    vec2 e=vec2(.00018,0.);
    return normalize(vec3(body(p+e.xyy)-body(p-e.xyy),body(p+e.yxy)-body(p-e.yxy),body(p+e.yyx)-body(p-e.yyx)));
}
// Studio cards and narrow strip boxes, evaluated in reflected direction.
vec3 studio(vec3 d,vec3 p){
    d=normalize(d+.13*p);
    float a=atan(d.x,-d.z+.000001);
    vec3 c=vec3(.022,.035,.06)*(.6+.4*d.y);
    c+=vec3(.36,.49,.72)*gauss((d.y-.2)/.27);
    c+=vec3(1.8,2.2,2.7)*gauss((a+.96)/.26)*smoothstep(-.5,.45,d.y);
    c+=vec3(.8,.92,1.)*gauss((a+.82)/.032)*smoothstep(.1,.6,d.y);
    c+=vec3(1.1,.96,.79)*gauss((a+.03)/.13)*smoothstep(.44,.84,d.y);
    c+=vec3(1.6,1.8,2.)*gauss((a-1.26)/.15);
    c+=vec3(1.2,1.32,1.5)*gauss((d.y+.14)/.063);
    if(uLightMode==2)c=.32*c+vec3(2.9,1.9,1.16)*gauss((d.y-.27)/.125);
    if(uLightMode==3)c=.41*c+vec3(.78,1.36,2.12)*gauss((d.z+.77)/.15);
    return c;
}
float band(float d,float w){return 1.-smoothstep(w-.55*px,w+.55*px,abs(d));}
vec3 target(vec2 p){
    vec2 q=p+vec2(.085,0);
    float r=length(q),a=atan(q.y,q.x+.000001);
    vec3 blue=vec3(.015,.63,.76),gold=vec3(1.57,.245,.038);
    vec3 c=vec3(.004,.015,.032)+vec3(.004,.037,.067)*gauss((r-.45)/.38);
    vec2 g=abs(fract(p/.1+.5)-.5)*.1;
    c+=vec3(.015,.038,.05)*band(min(g.x,g.y),.00085);
    for(int i=0;i<5;i++){
        float k=float(i),rad=.119+.112*k;
        vec3 h=mix(gold,blue,smoothstep(1.,3.,k));
        float segment=smoothstep(-.72,-.69,cos(a+.55*k-.6));
        c=mix(c,h*(.18+.82*segment)*(.82+.18*cos(a*2.+k)),band(r-rad,.038));
        c+=h*.42*band(r-rad-.048,.0014);
    }
    float tick=abs(fract(a*120./TAU+.5)-.5)*TAU/120.*r;
    float major=step(.95,cos(round(a*120./TAU)*TAU/5.));
    c+=vec3(.55,.83,.94)*band(tick,.0017+.001*major)*band(r-.636+.007*major,.011+.007*major);
    c+=vec3(1.,.84,.55)*band(r,.048);
    return c;
}
vec3 shade(vec3 o,vec3 d){
    float t=(glass-o.y)/d.y;
    vec3 p=o+t*d;
    if(edge(p.xz)<-.021){
        float bezel=smoothstep(.042,.045,-edge(p.xz));
        float reflection=.034+.966*pow(sat(1.+d.y),5.);
        vec3 c=mix(vec3(.003,.004,.008),target(p.xz),bezel);
        // The lifted sheet flags the overhead reflection on the cover.
        float flag=smoothstep(.82,1.02,p.x);
        float cover=(1.-flag)*smoothstep(-.24,-.18,p.x)*(1.-smoothstep(.65,.75,abs(p.z)));
        return c+reflection*studio(reflect(d,vec3(0,1,0)),p)*(1.-.84*cover);
    }
    for(int i=0;i<60;i++){
        p=o+t*d;
        if(p.y<0.)break;
        float h=body(p);
        if(h<.00009){
            vec3 n=normal(p);
            vec3 sky=studio(reflect(d,n),p);
            float trim=smoothstep(.079,.091,p.y);
            vec3 metal=vec3(.21,.26,.32)+trim*.28;
            vec3 c=metal*(sky*.66+.085);
            c*=1.-.75*band(p.y-.076,.0015);
            if(p.y>.092&&edge(p.xz)<-.014)c=.005+sky*(.04+.52*pow(sat(1.+dot(n,d)),5.));
            return c*smoothstep(-.012,.046,p.y);
        }
        t+=h;
    }
    vec2 x=(o-o.y/d.y*d).xz;
    float ao=1.-.63*exp(-max(0.,edge(x))/.048);
    float sh=smoothstep(-.12,.13,edge(x-vec2(.075,.053)));
    vec3 base=vec3(.067,.09,.124)*(.38+.84*gauss(length(x+vec2(1.,.9))*.54));
    if(uLightMode==2)base*=vec3(1.24,.84,.59);
    if(uLightMode==3)base*=.65+2.5*smoothstep(.35,1.55,-x.y);
    return base*ao*(.41+.59*sh);
}
// Unroll about the neutral axis. The lower skin meets the cover glass at y=glass.
vec2 sheet(vec3 p){
    vec2 q=vec2(p.x-hinge,glass+thick*.5+R-p.y);
    if(q.x<=0.)return vec2(q.x,R-q.y);
    return vec2(R*atan(q.x,q.y),R-length(q));
}
float film(vec3 p){
    vec2 s=sheet(p);
    float border=box(vec2(s.x-.371,p.z),vec2(.835,.718),.037);
    return box(vec2(border+.5,s.y),vec2(.5,.5*thick),.0015);
}
float integral(float x,float duty){return floor(x)*duty+min(fract(x),duty);}
vec3 render(vec3 o,vec3 d,vec3 right,vec3 up){
    float t=(.71-o.y)/d.y;
    float end=(glass-o.y)/d.y;
    for(int i=0;i<135;i++){
        vec3 p=o+t*d;
        float h=film(p);
        if(h<.000055){
            vec2 s=sheet(p);
            float angle=max(0.,s.x/R);
            vec3 tangent=vec3(cos(angle),sin(angle),0),n=vec3(-tangent.y,tangent.x,0);
            float mu=max(.001,-dot(n,d));
            vec3 v=refract(d,n,1./1.48);
            vec3 path=v*thick/max(.1,-dot(n,v));
            float dx=dot(path,tangent);
            // The visible slit is the overlap of the entry and exit apertures.
            float duty=sat(.14+abs(dx)/pitch);
            float phase=(s.x+.5*dx)/pitch+.5;
            vec3 grad=tangent+n*dot(d,tangent)/mu;
            float w=px*t/4.85*(abs(dot(grad,right))+abs(dot(grad,up)))/pitch;
            w=max(.03,w);
            float blocked=(integral(phase+.5*w,duty)-integral(phase-.5*w,duty))/w;
            blocked=mix(sat(blocked),duty,smoothstep(.42,.94,w));
            vec3 c=shade(p+path,d)*vec3(.83,.89,.92);
            vec3 ink=vec3(.004,.008,.014)*(.6+.4*n.y);
            c=mix(c,ink,blocked);
            // Light scattered by the cut laminate and the two clear skins.
            float margin=-box(vec2(s.x-.371,p.z),vec2(.835,.718),.037);
            float lip=exp(-max(0.,margin)*260.);
            float F=.038+.962*pow(sat(1.-mu),5.);
            c=mix(c,studio(reflect(d,n),p),F);
            c+=vec3(.14,.21,.26)*lip*(.4+.6*n.y);
            if(s.y<.0098){
                vec2 e=vec2(.00015,0.);
                vec3 en=normalize(vec3(film(p+e.xyy)-film(p-e.xyy),film(p+e.yxy)-film(p-e.yxy),film(p+e.yyx)-film(p-e.yyx)));
                vec3 rim=studio(reflect(d,en),p);
                float cut=band(abs(s.y)-.007,.0012);
                float rib=cos(TAU*s.x/pitch)*(1.-smoothstep(.28,.57,w));
                vec3 core=vec3(.015,.026,.039)*(1.+.33*rib)+vec3(.047,.093,.12)*cut;
                c=mix(core+rim*(.065+.17*cut),c,smoothstep(.0086,.0098,s.y));
            }
            return c;
        }
        t+=h*.88;
        if(t>end+.0001)break;
    }
    return shade(o,d);
}
void main(){
    float a=TAU*fract(uTime/3.);
    float yaw=.295+.43*sin(a-2.46);
    vec3 o=vec3(3.65*sin(yaw),3.32,3.65*cos(yaw));
    vec3 f=normalize(vec3(0,.062,0)-o);
    vec3 right=normalize(cross(f,vec3(0,1,0))),up=cross(right,f);
    float scale=max(3.32/uResolution.x,2.49/uResolution.y)*(uCamMode==1?.42:1.);
    px=scale;
    vec3 c=vec3(0);
    for(int i=0;i<4;i++){
        vec2 sub=vec2(.125,.375);
        if(i==1)sub=vec2(-.375,.125);
        if(i==2)sub=vec2(-.125,-.375);
        if(i==3)sub=vec2(.375,-.125);
        vec2 uv=(gl_FragCoord.xy+sub-uResolution*.5)*scale;
        vec3 d=normalize(f*4.96+right*uv.x+up*uv.y);
        c+=.25*render(o,d,right,up);
    }
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    // ACES fit, Krzysztof Narkowicz
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    fragColor=vec4(pow(clamp(c,0.,1.),vec3(1./2.2)),1.);
}
