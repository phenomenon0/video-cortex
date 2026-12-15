#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-12-birch-bark
// Paper birch | raking woodland light. Filmic curve by Krzysztof Narkowicz.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
float px;
float sat(float x){ return clamp(x,0.0,1.0); }
float hash(vec2 p){
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p){
    vec2 i=floor(p), f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fbm(vec2 p){
    return .56*noise2(p)+.28*noise2(p*2.07+11.)+.16*noise2(p*4.13-5.);
}
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float edge(float x){return smoothstep(-px*.65,px*.65,x);}
float n(vec2 p){return fbm(p)-.5;}
vec3 woods(vec2 p){
    float f=fbm(p*2.7+5.)+.14*p.y;
    vec3 c=mix(vec3(.012,.023,.019),vec3(.21,.29,.075),smoothstep(.25,.94,f));
    for(int i=0;i<5;i++){
        float k=float(i);
        float x=p.x+.12*p.y*sin(k*8.)+1.38-.66*k;
        c=mix(c,vec3(.044,.046,.03)*(.55+.6*f),.86*bell(x/.145));
    }
    for(int i=0;i<3;i++){
        vec2 g=p*(3.1+1.74*float(i))+13.2*float(i);
        vec2 id=floor(g),v=fract(g)-.5;
        float r=hash(id);
        float d=length(v+.37*(vec2(hash(id+43.),hash(id+18.))-.5));
        c+=vec3(.94,.99,.6)*sq(r)*smoothstep(.38,.8,f)*(.11+.28*r)*(1.-smoothstep(.11,.32,d));
    }
    return c;
}
// Ruptures extend around the trunk. Raised margins flank a corky core.
vec2 lenticels(vec2 p,float grain){
    vec2 a=vec2(0);
    for(int i=0;i<3;i++){
        float k=float(i);
        vec2 scale=vec2(1.45,6.6)*exp2(k);
        vec2 g=p*scale+11.27*k;
        g.x+=16.*hash(vec2(floor(g.y),k));
        vec2 id=floor(g);
        vec2 v=fract(g)-.5;
        float r=hash(id+4.),w=.05+.365*sq(r);
        v.y+=.38*(hash(id+1.)-.5)+.14*v.x*(hash(id+2.)-.5);
        float t=abs(v.x)/w;
        float h=(.024+.112*sq(r))*sat(1.-t*t);
        float d=max((abs(v.y)-h)/scale.y,(abs(v.x)-w)/scale.x);
        d+=grain*.024/exp2(k);
        float strength=smoothstep(.26,.72,r)*(.35+.65*hash(id+5.));
        a=max(a,vec2(edge(-d)*(.8+.38*grain),bell(d*scale.y*15.))*strength);
    }
    return a;
}
// Detached strip in local projection. Radius dies away into attached paper.
void peel(inout vec3 c,vec2 p,vec2 center,float span,float radius,float slope,vec3 L){
    vec2 q=p-center;
    float t=q.x/span;
    float rag=n(p*vec2(37.,65.))*.018+n(p*174.)*.009;
    float s=sat(1.-t*t+.19*n(vec2(q.x*11.,center.y*30.)));
    float r=radius*sqrt(s)*(.87+.35*t+.34*n(vec2(q.x*7.,31.)));
    float y=q.y-slope*q.x-.037*s+.032*n(vec2(q.x*6.,center.y*23.))+.28*rag;
    float gap=r*(3.5+1.8*n(vec2(q.x*9.,4.)))+rag;
    float mask=edge((1.-abs(t))*span+rag)*smoothstep(0.,.006,r);
    float fibre=n(p*vec2(19.,145.));
    vec3 copper=mix(vec3(.38,.135,.052),vec3(.92,.55,.29),sat(.5+1.36*fibre+.55*n(p*16.)));
    c=mix(c,copper,mask*edge(y+gap)*edge(-y));
    float travel=max(0.,-y-r);
    float shadow=mask*edge(-y)*exp(-travel/max(.001,r*(.5+1.45*L.y)));
    c*=1.-.84*shadow;
    float v=clamp(y/max(.0001,r),-1.,1.);
    float z=sqrt(max(0.,1.-v*v));
    float roll=.37+.8*max(0.,dot(vec3(0.,v,z),L));
    vec3 paper=mix(vec3(.53,.25,.10),vec3(.96,.865,.683),smoothstep(-.86,.25,v));
    paper*=roll*(1.+.44*fibre+.14*n(p*220.));
    c=mix(c,paper,mask*edge(r-abs(y)+.32*rag));
    c*=1.-.58*mask*bell((y-r)/.002);
    c+=vec3(.31,.25,.16)*mask*bell((y+gap)/.003);
}
// Transverse scroll projected past the trunk. The end is seen obliquely.
vec3 scroll(vec3 c,vec2 p,vec3 L){
    float t=sat((p.x-.445)/.608);
    float r=.039*sqrt(t)*(.67+.37*t+.37*n(vec2(p.x*14.,19.)));
    float y=p.y-.145-.036*sin(4.2*t)-.077*t*t-.011*n(vec2(p.x*16.,12.));
    float fibre=n(p*vec2(27.,191.));
    float u=(p.x-1.053+.004*fibre+.28*y)/.018;
    float v=y/max(.0001,r);
    float d=length(vec2(u,v));
    // The lamina is still attached above the roll, ending in a torn tongue.
    float fray=.012*n(p*vec2(55.,128.))+.004*n(p*215.);
    float height=(.091+.037*n(vec2(9.*p.x,3.)))*smoothstep(.0,.31,t);
    float cut=.983-p.x-.94*y+.038*n(p*vec2(14.,101.));
    float skin=edge(min(cut,min(height-y+fray,y)))*smoothstep(.0,.14,t);
    float lift=sat(y/max(.001,height));
    float tear=bell((cut-.007)*107.);
    float folds=sin(11.*t+lift*2.+fibre*.4);
    vec3 leaf=mix(vec3(.73,.47,.25),vec3(.93,.86,.7),lift);
    leaf*=(.46+.26*folds+.21*L.y+.16*L.x)*(.94+.69*fibre+.28*n(p*152.));
    leaf*=1.-.64*lenticels(p+vec2(.32,2.3),fibre).x-.18*tear;
    leaf+=vec3(.49,.37,.26)*bell((height-y+fray)*480.);
    leaf+=vec3(.23,.095,.026)*smoothstep(.71,.94,p.x)*(.8+.4*fibre);
    float bed=edge(.835-p.x)*smoothstep(.0,.25,t)*edge(y+.043*t+fray)*edge(height-y+fray);
    c=mix(c,vec3(.27,.112,.042)*(.83+.7*fibre),bed);
    c=mix(c,leaf,skin);
    float alpha=edge(r-abs(y)+.003*fibre)*edge(p.x-.445)*edge(1.10-p.x);
    float z=sqrt(max(.0,1.-sq(clamp(v,-1.,1.))));
    vec3 normal=normalize(vec3(-.46*z,v,z));
    float lambert=max(0.,dot(normal,L));
    vec3 paper=mix(vec3(.44,.19,.073),vec3(.86,.71,.49),smoothstep(-.88,.41,v));
    float line=abs(v-.43+.36*sin(5.*t)+.16*fibre);
    paper*=(.18+.78*lambert)*(.92+.81*fibre+.38*n(p*108.));
    paper*=1.-.65*bell(line*15.)*smoothstep(.35,.62,t);
    paper+=vec3(.24,.17,.08)*bell((line-.095)*20.);
    paper*=1.-.6*lenticels(vec2(p.x,y)+7.,fibre).x;
    float end=edge((1.-d)*.044);
    float a=atan(v,abs(u)<.00001?.00001:u);
    float spiral=fract(d*2.35-a/6.2831853);
    vec3 inset=vec3(.078,.031,.012)*(.6+.5*d);
    inset+=vec3(.47,.235,.115)*smoothstep(.2,.89,d)*bell((spiral-.5)*11.);
    inset+=vec3(.48,.33,.16)*bell((d-.96)*15.);
    paper=mix(paper,inset,end);
    float shadow=smoothstep(.0,.093,.84-p.x)*smoothstep(.0,.24,t)*bell((y+(1.23+L.y)*r)/max(.001,1.18*r));
    c*=1.-.57*shadow;
    return mix(c,paper,max(end,alpha*(1.-step(0.,u)*(1.-end)))*smoothstep(0.,.18,t));
}
vec3 film(vec3 x){
    x=max(x,vec3(0.));
    return pow(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.),vec3(.45455));
}
void main(){
    float zoom=uCamMode==1?.413:1.;
    px=2.*zoom/uResolution.y;
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
    if(uCamMode==1)p+=vec2(.634,.083);
    float phase=6.2831853*fract(uTime/3.);
    vec3 L=normalize(vec3(-.32+.74*cos(phase),.64+.29*sin(phase),.73));
    if(uLightMode==2)L=normalize(vec3(-1.,.35,.12));
    if(uLightMode==3)L=normalize(vec3(.84,.45,-.64));
    float center=.11*p.y-.045+.022*n(vec2(2.,p.y*3.));
    float radius=.872-.032*p.y+.012*n(vec2(17.,p.y*8.))+.006*n(p*85.);
    float x=clamp((p.x-center)/radius,-.99999,.99999);
    float z=sqrt(1.-x*x);
    vec2 uv=vec2(asin(x)*.87,p.y);
    vec2 q=uv-vec2(-.31,.239);
    q.y+=.09*q.x;
    float m=length(q*vec2(3.3,5.6));
    uv.y+=.068*uv.x-.04*uv.x*uv.x+.044*n(uv*3.1)+.012*n(uv*13.)-.055*exp(-m*m)*tanh(q.y*8.);
    float cloud=n(uv*vec2(4.,6.));
    float grain=n(uv*vec2(63.,186.));
    float silk=n(uv*vec2(11.,114.));
    float chips=n(uv*vec2(109.,83.));
    vec2 pores=lenticels(uv,grain);
    float stain=smoothstep(.02,.39,cloud+.45*silk+.27*chips);
    vec3 c=mix(vec3(.85,.814,.723),vec3(.48,.316,.202),stain);
    c*=1.+.42*silk+.29*grain+.22*chips;
    c=mix(c,vec3(.039,.02,.012),sat(pores.x*1.63));
    float ring=m+.21*n(q*17.)+.083*n(q*62.);
    float seam=abs(q.y+.081*abs(q.x)*3.+.043*n(q*19.)+.018*chips);
    float split=bell(seam/.026)*bell(q.x/.32);
    float scab=sat((1.-smoothstep(.33,.78,ring+.32*silk))+split);
    c=mix(c,vec3(.087,.044,.025)*(.98+1.6*chips+.95*grain),scab);
    float crust=n(q*vec2(48.,35.))+.48*n(q*144.);
    float collar=bell((ring-.72)*5.);
    float fault=abs(q.y+.055*abs(q.x)*4.+.015*n(q*32.)+.006*crust);
    float crack=bell(fault/(.003+.014*bell(q.x/.18)))*bell(q.x/.37);
    c=mix(c,vec3(.165,.078,.035)*(1.+1.85*crust),.86*scab);
    c*=1.-.75*crack-.21*collar;
    c*=1.+.38*collar*sin(36.*ring+3.*crust);
    float relief=.009*cloud+.0014*silk+.00065*grain+.0009*chips+.0012*pores.y-.0023*pores.x+.029*bell((m+.067*n(q*11.)-.86)*2.7)-.007*split+.004*scab*crust-.004*crack;
    vec2 grad=vec2(dFdx(relief)*z,dFdy(relief))/px;
    vec3 N=normalize(vec3(x,0,z)-vec3(z,0,-x)*grad.x-vec3(0,grad.y,0));
    peel(c,uv,vec2(.12,-.39),.728,.052,-.058,L);
    peel(c,uv,vec2(-.77,.69),.52,.03,.10,L);
    // The free roll replaces the attached layer on this side.
    peel(c,uv,vec2(.53,.62),.297,.009,-.02,L);
    peel(c,uv,vec2(-.71,-.72),.24,.014,-.06,L);
    peel(c,uv,vec2(-.22,-.615),.33,.006,-.03,L);
    float sunspot=smoothstep(.26,.61,fbm(p*2.3+vec2(.28*cos(phase),.26*sin(phase))+17.));
    float key=max(0.,dot(N,L)+.065)*(.21+.98*sunspot);
    vec3 light=vec3(.135,.161,.193)*(.66+.34*z)+vec3(1.28,1.08,.79)*key;
    vec3 col=c*light+.084*sq(1.-z);
    col=mix(woods(p),col,edge(radius-abs(p.x-center)));
    col=scroll(col,p,L);
    col=film(col*(1.-.12*dot(p,p)));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
