#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-01-bark-lenticels
// Cherry periderm | tangential expansion and broken cork
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime, uOpen;
uniform int uCamMode, uLightMode;
out vec4 fragColor;
const float PI=3.14159265;
const float TAU=6.28318531;
float hash(vec2 p){
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p){
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fbm(vec2 p){
    mat2 turn=mat2(.8,.6,-.6,.8);
    return .55*noise2(p)+.27*noise2(turn*p*2.13+5.)
         +.13*noise2(p*4.57-9.)+.05*noise2(turn*p*9.12);
}
float gauss(float x){return exp(-x*x);}
vec3 grove(vec2 p){
    vec2 q=p+vec2(.31,.08);
    float canopy=fbm(q*1.45)+.14*q.y;
    float trunk=gauss((q.x-.78+.32*q.y)/.23)+gauss((q.x+1.02-.15*q.y)/.12);
    float f=smoothstep(.1,.92,canopy-.28*trunk);
    vec3 c=mix(vec3(.006,.019,.018),vec3(.16,.22,.068),f*f);
    for(int i=0;i<3;i++){
        vec2 g=q*(1.75+float(i)*1.27)+float(i)*32.4;
        vec2 cell=floor(g);
        for(int x=-1;x<=1;x++)for(int y=-1;y<=1;y++){
            vec2 id=cell+vec2(x,y);
            vec2 r=g-id-vec2(hash(id+7.),hash(id+27.));
            float rad=.12+.32*hash(id+18.);
            float lens=1.-smoothstep(rad*.65,rad+.13,length(r));
            c+=lens*mix(vec3(.28,.38,.095),vec3(1.,.96,.67),hash(id+90.))
                *smoothstep(.59,1.,hash(id+1.5))*f*(.12+.57*f);
        }
    }
    return c;
}
// Track the widest rupture where expanding pores coalesce.
vec4 bark(vec2 p,out float rough){
    float weather=fbm(p*vec2(5.,3.));
    vec2 uv=p;
    uv.y+=.045*(weather-.5)+.005*(noise2(p*vec2(26,12))-.5);
    float line=noise2(uv*vec2(6.,115.));
    float grain=noise2(uv*vec2(32.,382.));
    float fleck=noise2(p*314.);
    float fold=fbm(uv*vec2(3.,27.));
    float stain=fbm(uv*vec2(14.,5.));
    float flake=smoothstep(.58,.69,.62*fold+.38*stain+.05*(grain-.5));
    vec3 c=mix(vec3(.048,.013,.009),vec3(.225,.067,.033),smoothstep(.23,.8,.5*fold+.5*weather));
    c=mix(c,vec3(.24,.16,.12),flake*.47);
    c*=.48+.37*line+.34*grain+.33*fleck+.45*(stain-.5);
    float h=.008*fold+.001*line+.00045*grain+.00036*fleck+.002*flake;
    // A thin surface layer loosens along the grain. Its edge rises
    // on one side only and breaks off at a sharp change of colour.
    float tear=.62*noise2(uv*vec2(3.,16.))+.23*fold+.10*line+.026*fleck-.74;
    float lifted=smoothstep(-.022,.022,tear);
    float curl=gauss((tear+.026)/.052)*(1.-lifted);
    h+=.0032*curl-.0017*lifted;
    c=mix(c,c*vec3(.57,.45,.42),lifted);
    c=mix(c,vec3(.32,.18,.09),.33*curl);
    float best=-1.,shoulder=0.,seam=0.;
    vec2 g=uv*vec2(2.35,5.3),cell=floor(g);
    float bend=noise2(p*vec2(11,6))-.5;
    float chip=noise2(p*vec2(95,48))-.5;
    float split=noise2(p*vec2(192,38));
    for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
        vec2 id=cell+vec2(x,y);
        float seed=hash(id+9.3);
        vec2 q=(g-id-.12-.76*vec2(hash(id+3.),hash(id+8.)))/vec2(2.35,5.3);
        float w=.016+.255*seed*seed;
        float t=q.x/w;
        float a=.004+.021*seed*(.55+.72*hash(id+21.));
        float dy=q.y+q.x*(hash(id+17.)-.5)*.15+.012*bend+.004*chip+.002*(fleck-.5);
        float d=a*(1.-abs(t)*t*t*(.78+.42*hash(id+43.)))-abs(dy)+a*(.35*chip+.19*(split-.5)+.46*bend);
        best=max(best,d);
        shoulder=max(shoulder,gauss(d/(.007+.63*a)));
        seam=max(seam,gauss((dy+.004*chip)/(.0014+.002*split))*smoothstep(.0,.007,d));
    }
    float rim=gauss((best+.002)/(.004+.002*line));

    float core=smoothstep(-.002,.003,best);
    float pit=smoothstep(.55,.8,split+.42*(fleck-.5));
    seam*=smoothstep(.41,.8,noise2(p*vec2(22.,47.)));
    float plug=smoothstep(-.002,.007,best)*(.36+.64*noise2(p*vec2(53,66)));
    float grit=noise2(p*vec2(618,531)+chip);
    h+=.00088*(grit-.5)*core;
    h+=.007*shoulder+.005*rim+.008*plug-.004*core+.0017*core*(fleck-pit)-.0025*core*seam;
    c=mix(c,vec3(.46,.213,.076),rim*(.42+.39*line));
    c=mix(c,vec3(.46,.265,.138)*(.26+.66*fleck+.5*grit)*(.41+plug)*(1.-.69*pit)*(1.-.8*seam),core);
    c*=1.-.53*gauss((best-.003)/.0026);
    rough=clamp(.14+.11*stain+.16*flake+.56*shoulder,0.,1.);
    return vec4(c,h);
}
vec3 film(vec3 c){
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
}
void main(){
    float phase=TAU*fract(uTime/3.);
    float zoom=uCamMode==1?.4:1.;
    float px=2.*zoom/uResolution.y;
    vec2 screen=(gl_FragCoord.xy-.5*uResolution)*px;
    vec2 p=mat2(.9285,-.3714,.3714,.9285)*screen;
    float axis=-.056+.061*sin(1.83*p.y);
    float radius=.81-.057*p.y+.009*noise2(vec2(12.*p.y,5.));
    if(abs(p.x-axis)>radius+px){
        vec3 bg=film(grove(screen));
        if(uLightMode==1)bg=vec3(dot(bg,vec3(.2126,.7152,.0722)));
        fragColor=vec4(bg,1.);
        return;
    }
    float x=clamp((p.x-axis)/radius,-.99999,.99999);
    float z=sqrt(1.-x*x);
    vec2 uv=vec2(.81*asin(x),p.y+.16*z);
    float rough;
    vec4 b=bark(uv,rough);
    vec3 base=normalize(vec3(x,.16*z+.057-.112*x*cos(1.83*p.y),z));
    vec3 tangent=normalize(vec3(z,0.,-x));
    vec3 up=cross(base,tangent);
    float tmp;
    vec2 e=vec2(max(.00083,px*.64),0.);
    vec2 slope=vec2(bark(uv+e.xy,tmp).a-bark(uv-e.xy,tmp).a,
                    bark(uv+e.yx,tmp).a-bark(uv-e.yx,tmp).a)/(2.*e.x);
    slope*=.72/(1.+.55*length(slope));
    vec3 n=normalize(base-slope.x*tangent-slope.y*up);
    float az=.98*cos(phase)-.08;
    vec3 L=normalize(vec3(sin(az),.68+.31*sin(phase),cos(az)));
    if(uLightMode==2)L=normalize(vec3(-1.,.42+.33*sin(phase),.11+.13*cos(phase)));
    if(uLightMode==3)L=normalize(vec3(.91,.28+.42*sin(phase),-.56+.18*cos(phase)));
    float cosL=dot(base,L);
    vec2 along=vec2(dot(tangent,L),dot(up,L));
    float vis=1.;
    for(int i=1;i<=4;i++){
        float dist=.0016*float(i*i);
        float block=bark(uv+dist*along,tmp).a-b.a-.0005;
        vis=min(vis,smoothstep(-.32,.43,cosL-block/dist));
    }
    float direct=max(0.,dot(n,L))*(.18+.82*vis)*smoothstep(-.18,.12,cosL);
    float dap=.38+.65*smoothstep(.27,.61,fbm(uv*1.91+3.));
    vec3 H=normalize(L+vec3(0,0,1));
    float sheen=exp(-((n.x-H.x)*(n.x-H.x)+.32*(n.y-H.y)*(n.y-H.y))/(rough*rough));
    vec3 c=b.rgb*(vec3(.19,.255,.34)+vec3(1.42,1.13,.82)*direct*dap)
        +vec3(1.,.89,.72)*sheen*.19*(1.-rough)*direct*dap
        +vec3(.022,.034,.044)*gauss((n.x-.92)/.23)*(1.-rough);
    float mask=1.-smoothstep(-px,px,abs(p.x-axis)-radius);
    c=film(mix(grove(screen),c,mask));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
