#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float W=.47,H=.568,C=.61;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float hash(vec2 p){
    uvec2 q=uvec2(ivec2(p));
    uint h=q.x*1597334677u+q.y*3812015801u;
    h=(h^(h>>16))*2246822519u;
    return float(h^(h>>13))*2.3283064e-10;
}
float noise(vec2 p){
    vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y)-.5;
}
vec2 dir(float a){return vec2(cos(a),sin(a));}
vec2 perp(vec2 x){return vec2(-x.y,x.x);}
vec3 film(vec3 x){return sqrt(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.));}
vec3 V=normalize(vec3(.79,.182,1.)),X,Y;
vec2 project(vec3 p){return vec2(dot(p,X),dot(p,Y));}
float a,b,R;
vec2 F,O,E,T;
// Orthographic ray. Largest signed depth wins.
// IDs: stage, winding, backing, core, loose tape, laminate edge.
vec3 scene(vec2 uv){
    vec3 p=X*uv.x+Y*uv.y;
    vec2 d=normalize(V.xy),n=perp(d);
    float scale=length(V.xy),h=dot(p.xy,n),k=dot(p.xy,d);
    float t=(W-p.z)/V.z,farT=(-W-p.z)/V.z;
    vec2 cap=p.xy+t*V.xy;
    float r=length(cap);
    int id=0;
    float best=-100.,s=0.;
    vec2 N=vec2(0);
    if(r<=1. && r>=H){best=t; id=1;}
    if(id==0){
        if(abs(h)<1.){
            float q=(sqrt(1.-h*h)-k)/scale;
            if(q<=t&&q>=farT){best=q;id=2;N=p.xy+V.xy*q;s=a-atan(-N.x,N.y);}
        }
        if(abs(h)<H){
            float q=(-sqrt(H*H-h*h)-k)/scale;
            if(q<=t&&q>=farT&&q>best){best=q;id=3;N=-(p.xy+V.xy*q)/H;}
        }
    }
    if(id!=1 && uv.y>.02){
        // Cylindrical bend and its tangent extension
        float l=h-dot(O,n);
        if(abs(l)<R){
            for(int j=0;j<2;j++){
                float q=(dot(O,d)-k+(j==0?1.:-1.)*sqrt(R*R-l*l))/scale;
                vec2 m=(O-p.xy-q*V.xy)/R;
                if(dot(m,dir(a))<=0.&&dot(m,T)>=0.&&q>best&&q<t&&q>farT){float ang=atan(-m.x,m.y);best=q;id=4;N=m;s=R*(ang-a);}
            }}
        float q=dot(E-p.xy,perp(T))/dot(V.xy,perp(T));
        float along=dot(p.xy+q*V.xy-E,T);
        if(along>=0.&&q>best&&q<t&&q>farT){id=4;best=q;N=perp(T);s=R*(b-a)+along;}
        // Exposed laminate edge, on the near end plane.
        vec2 edgePt=O-cap;
        float side=dot(cap-E,perp(T));
        if((dot(cap-E,T)>0.&&side<.005&&side>=0.)||
        (dot(cap-E,T)<=0.&&dot(cap-F,dir(a))>=0.&&
        dot(edgePt,edgePt)<=R*R&&dot(edgePt,edgePt)>sq(R-.005)))id=5;
    }
    vec3 P=p+best*V;
    vec3 L=normalize(uLightMode==2?vec3(-1,.25,.13):uLightMode==3?vec3(-.25,.63,-1):vec3(-.56,1,.66));
    vec3 light=vec3(1.14,.98,.82);
    vec3 col;
    if(id==5)return vec3(1.6,.31,.07)*(.83+.38*noise(cap*222.));
    if(id==0){
        vec2 g=(p-V*((p.y+1.)/V.y)).xz;
        float u=g.x+.38*g.y;
        float occ=1.-.83*exp(-sq(g.x*2.)-sq(max(abs(g.y)-W,0.)*6.));
        occ*=1.-.68*exp(-sq((g.x-.48)*.91)-sq(g.y*1.36));
        float rough=abs(g.y)>4.?0.:noise(g*4.)+.48*noise(g*13.)+.22*noise(g*45.)+.26*noise(g*vec2(24,101));
        col=vec3(.025,.055,.069)*(.48+2.2*bell((u+1.)*.85)+.55*bell((u-2.5)*2.))*(1.+rough*.56*bell(g.y*.4))*occ;
        col+=vec3(.069,.115,.135)*bell((u+5.)*.6)*bell((g.y+6.)*.24);
        col+=vec3(.15,.032,.008)*exp(-sq(g.x*.9)-sq(g.y*1.4))*occ;
    }else if(id==1){
        vec2 radial=cap/r;
        float grain=noise(cap*330.);
        float lane=(r+.0014*radial.x*radial.y+.0006*noise(cap*17.))*148.;
        float ridge=sin(lane*6.283)*(uCamMode==1?1.:smoothstep(280.,970.,uResolution.y));
        float fiber=hash(vec2(floor(lane),1.))-.5;
        float shade=.46+.35*cap.y+.23*cap.x;
        shade+=.24*bell((cap.x-.5*cap.y+.38)*3.);

        col=vec3(.98,.105,.025)*(shade*(.77+.17*ridge+.34*fiber+.33*grain));
        if(r<C)col=vec3(.62,.36,.18)*shade*(.9+.46*grain+.17*ridge);
        col*=1.-.65*bell((r-C)*370.);
        col+=vec3(1.,.58,.3)*(.55*bell((r-.996)*290.)+.32*bell((r-H)*400.))*max(.0,dot(cap,L.xy)+.3);
        col*=.36+1.04*max(0.,L.z);
        col+=vec3(.22,.092,.037)*exp(17.*(dot(radial,vec2(-.666,.746))-1.))*(.6+.32*ridge+.55*grain);

    }else if(id==3){
        vec2 z=vec2(atan(N.y,N.x),P.z);
        float fleck=noise(z*vec2(76,260))+.6*noise(z*200.);
        float ao=.08+.98*sq(P.z+.47);
        float seam=fract((P.z+.22*z.x)*1.447);
        ao*=1.-.72*bell((seam-.5)*186.)+.38*bell((seam-.51)*130.);
        ao+=.65*bell((P.z+W)*6.);

        col=vec3(.42,.226,.107)*(.75+.55*fleck+.27*noise(z*12.)+.21*noise(z*vec2(34,8)))*(.21+max(0.,dot(N,L.xy)))*ao;
        col+=vec3(.045,.016,.009)*(.9+N.y);
    }else{
        bool glue=dot(N,V.xy)<0.;
        vec3 normal=vec3(glue?-N:N,0.);
        // Same material distance on either side of the release point.
        vec2 st=vec2(s-a,P.z);
        float grain=noise(st*290.);
        float ripple=noise(st*vec2(5.,46.))+.5*noise(st*vec2(13.,95.));
        vec2 thread=st*vec2(563,516)+vec2(ripple,grain)*.54;
        float weave=sin(thread.x)*cos(thread.y)*(uCamMode==1?1.:smoothstep(310.,940.,uResolution.y));
        float tooth=noise(st*vec2(88,157));
        normal=normalize(normal+vec3(perp(N)*(.024*grain+.018*weave+.027*tooth),ripple*.14));
        float diffuse=max(dot(normal,L),0.);
        float edge=bell((abs(P.z)-W)*250.);
        float spec=dot(normal,normalize(V+L));
        float refl=bell((normal.y-.86)*12.)+1.3*bell((normal.y-.17)*21.);
        vec3 dye=glue?vec3(.94,.16,.06):vec3(.92,.062,.012);
        float ao=id==4?(glue?smoothstep(.13,.71,s):1.):smoothstep(.03,.81,s);
        if(id==2&&s<0.)ao=1.;
        col=dye*(.13+.12*normal.y+light*diffuse+.098*max(0.,-normal.y))*(.92+.36*grain+.18*weave+.11*ripple+.2*tooth);
        col+=vec3(.84,.93,1.)*(.118*refl+1.2*exp(65.*(spec-1.))+.34*edge);
        if(glue){
            float wet=noise(st*vec2(14,60))+.45*noise(st*vec2(32,130));
            float soft=bell((s-1.28+.14*ripple)*3.);
            float streak=bell((normal.x-.373)*11.);
            float pits=smoothstep(.26,.49,tooth+.38*grain);

            col+=vec3(1.,.295,.118)*(.18+.08*wet+.091*grain+.054*weave+.15*normal.x);
            col+=vec3(.96,.81,.71)*(.14*soft+.21*streak+.29*edge+.073*pits+.058*tooth+.05);
        }
        col*=.13+.87*ao;
        if(id==2&&s>0.)col+=vec3(.071,.012,.004)*bell((s-.31)*5.);
        col+=dye*.052;
    }
    return col;
}
void main(){
    float phase=6.2831853*fract(uTime/3.);
    float f=uOpen>0.?clamp((uOpen-.01)/.99,0.,1.):.5-.5*cos(phase+.12*sin(2.*phase));
    float lag=uOpen>0.?0.:sin(phase);
    a=-1.04+.61*f;b=.52+.37*f+.091*lag;R=.39+.14*f-.053*lag;
    F=perp(dir(a));O=F*(1.+R);T=dir(b);E=O-R*perp(T);
    X=normalize(vec3(V.z,0.,-V.x));Y=cross(V,X);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec2 center=uCamMode==1?project(vec3(F,.23))+vec2(.17,.055):vec2(.52,.13);
    float size=uCamMode==1?1.13:2.86;
    vec3 c=vec3(0);
    vec2 offset=vec2(.28,.219)/uResolution.y;
    c=scene(center+size*(uv-offset))+scene(center+size*(uv+offset));
    c=film(c*.5*(1.-.55*dot(uv,uv)));
    c+=.014*(hash(gl_FragCoord.xy)-.5);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
