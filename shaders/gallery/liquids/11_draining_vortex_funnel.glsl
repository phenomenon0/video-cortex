#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-liquids-lib-11-draining-vortex-funnel
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// Side view of a steady draining tank with a continuously supplied dye tracer.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
const float TAU=6.28318530718,H=.54,B=-.755,S=.154;
float t,px;
float sq(float x){return x*x;}
float gauss(float x){return exp(-x*x);}
float hash(vec2 p) {
    vec3 q=fract(p.xyx*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p) {
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
vec2 axis(float d){
    return (.017+.069*exp(-3.*max(d,0.)))*smoothstep(0.,.36,H-B-d)*
       vec2(cos(t-4.*d)+.31*sin(2.*t-8.*d),sin(t-4.*d));
}
float field(vec3 p){
    float d=H-p.y;
    vec2 q=p.xz-axis(d);
    float r=length(q),a=atan(q.y,q.x+.000001);
    float w=a+4.*log(r+.08)-t;
    float wave=.008*sin(2.*w+1.2)+.004*sin(3.*w+t+3.*r)+.0018*sin(6.*w+7.*r);
    float swell=.005*sin(7.*p.x+5.*p.z-t)+.003*sin(12.*p.z-3.*p.x-2.*t);
    return (d+swell+wave*exp(-1.4*r))*sq(r+.077+wave*.46)-.024;
}
vec3 normalAt(vec3 p){
    vec2 e=vec2(.00065,0.);
    return normalize(vec3(field(p+e.xyy)-field(p-e.xyy),field(p+e.yxy)-field(p-e.yxy),field(p+e.yyx)-field(p-e.yyx)));
}
vec3 lab(vec3 r){
    if(uLightMode==2)r.xz=mat2(.6,.8,-.8,.6)*r.xz;
    if(uLightMode==3)r.x=-r.x;
    float x=r.x+.16*r.y;
    vec3 c=vec3(.008,.022,.041)+vec3(.048,.21,.28)*smoothstep(-.4,.9,r.y);
    c+=vec3(3.,4.,4.4)*(1.-smoothstep(.09,.15,abs(x+.52)))*smoothstep(-.28,.04,r.y);
    c+=vec3(4.,3.3,2.4)*gauss((x-.74)*24.);
    c+=vec3(.31,.82,1.)*gauss((r.y+.18)*17.);
    c+=vec3(2.,2.8,3.)*gauss((r.y-.82)*12.);
    c+=vec3(.06,.21,.3)*gauss((r.z+.34)*4.)+vec3(1.4,2.,2.4)*gauss((x-.35)*37.)*smoothstep(-.72,.36,r.y);
    return c;
}
float caustic(vec2 p){
    p+=.092*vec2(sin(6.*p.y+t)+.4*sin(12.*p.x+2.*t),sin(5.*p.x-t));
    float k=sin(7.*p.x+4.*p.y+t)+.7*sin(9.*p.y-t)+.53*sin(14.*p.x-8.*p.y+2.*t);
    return .24*gauss(2.*k)+.56*gauss(7.*k);
}
vec3 back(vec2 p){
    float x=p.x+.14*p.y;
    if(uLightMode==3)return vec3(.05,.11,.2)+vec3(1.8,2.1,2.3)*gauss(2.5*x);
    if(uLightMode==2)x=-x+.52;
    return vec3(.009,.025,.052)+vec3(.47,.82,.93)*gauss((x+.39)*1.43)
           +vec3(.35,.49,.54)*gauss((x-.98)*5.)+vec3(.34,.42,.44)*gauss((x+.81)*13.);
}
vec3 bed(vec2 q){
    float r=length(q),a=atan(q.y,q.x+.00001);
    float light=gauss((q.x+.48)*1.6);
    vec3 c=vec3(.035,.107,.14)*(.38+light+1.1*caustic(q+.09*noise2(6.*q))+.15*noise2(q*220.));
    c*=.42+.58*smoothstep(.24,.41,r);
    if(r<.3){
        float f=.045+1.32*gauss(5.*(cos(a)+.5))+.56*gauss(9.*(cos(a)-.79));
        f*=.78+.39*noise2(vec2(340.*r,1.));
        f+=1.3*gauss((r-.282)*144.)+.94*gauss((r-.137)*200.);
        f*=1.-.84*gauss((r-.257)*210.);
        c=mix(vec3(.003,.009,.016),vec3(.46,.62,.65)*f,smoothstep(.112,.134,r));
    }
    return c;
}
vec3 tank(vec2 p){
    float d=H-p.y;
    vec2 q=p+vec2(.008*sin(5.*p.y+t),.005*sin(6.*p.x-t));
    vec3 water=back(q)*exp(-vec3(3.4,1.88,1.56)*(d+.17));
    water+=vec3(.002,.012,.024)+vec3(.06,.19,.23)*caustic(vec2(q.x,q.y*.25))*exp(-3.*d);
    float z=(B-p.y)/S;
    if(z> -1.) water=bed(vec2(p.x,z))*exp(-vec3(.74,.29,.16)*(1.-z))+.008;
    water*=.56+.44*gauss(p.x*.92);
    water*=.73+.27*smoothstep(0.,.084,abs(p.y-B-S));
    return water;
}
vec3 shade(vec3 p,bool under){
    vec3 ray=normalize(vec3(0.,-S,-1.));
    vec3 n=normalAt(p)*(under?1.:-1.);
    float d=H-p.y;
    vec2 q=p.xz-axis(d);
    float a=atan(q.y,q.x+.00001),r=length(q);
    // Shear small wave packets around the free surface as the radius shrinks.
    float h=log(max(.008,d+.07));
    float w=a-3.1*h+t;
    vec2 flow=vec2(cos(w),sin(w));
    vec2 v=flow*(2.+6.*r)+vec2(2.*h,4.*h);
    vec2 ripple=vec2(noise2(v),noise2(v+51.))-.5;
    ripple+=.46*(vec2(noise2(2.7*v),noise2(2.7*v+52.))-.5);
    ripple+=.2*(vec2(noise2(6.3*v),noise2(6.3*v+59.))-.5);
    n=normalize(n+vec3(ripple.x,ripple.y,.0)*(.048+.092*smoothstep(.045,.28,d)));
    vec3 ref=reflect(ray,n);
    vec3 tx=refract(ray,n,under?1.333:.75);
    float fres=.021+.979*pow(1.-clamp(dot(-ray,n),0.,1.),5.);
    if(under)fres=mix(1.,fres,smoothstep(.56,.84,dot(-ray,n)));
    vec3 lens=back(p.xy+.88*n.xy)*vec3(.39,.71,.76)*exp(-.72*d);
    if(!under)lens=tank(p.xy+.22*tx.xy-.16)*.64;
    else lens+=lab(normalize(vec3(1.52*n.x,n.y,-.42)))*.21;

    vec3 c=mix(lens,lab(ref)*(.52+.44*smoothstep(-.2,.43,ref.y)),fres);
    c+=vec3(.012,.052,.069)*(.55+.45*sin(3.*w+1.8*ripple.y));

    c+=vec3(.7,.93,1.)*gauss((ref.x+.16)*29.)*.29*smoothstep(.04,.31,dot(-ray,n));
    // A dye characteristic has a - 4.25 log(depth + .07) + time constant.
    float s=a-4.25*h+t+.41*ripple.x+.07*sin(11.*h-4.*t);
    float filament=.66+.34*noise2(vec2(7.*h-3.*t,1.6*sin(s)));
    float strand=sin(.5*s);
    float dye=gauss((12.+5.*filament)*strand)+.40*gauss(29.*sin(.5*s+.17+.11*ripple.y))+.18*gauss(5.*strand);
    c=mix(c,vec3(1.3,.087,.017)*(.6+.48*n.z),min(.93,.92*dye*filament)*smoothstep(.02,.11,d));
    if(under){
        c=mix(c,vec3(.012,.071,.098),.36*smoothstep(1.05,1.35,d));
        c*=1.-.8*smoothstep(1.28,1.316,d);
    }
    return c;
}
vec3 render(vec2 uv){
    vec2 p=(uv-uResolution*.5)*px;
    if(uCamMode==1)p.y+=.385;
    vec3 c=tank(p);
    float front=H-S;
    float rear=H+S;
    for(int k=0;k<3;k++){
        front+=field(vec3(p.x,front+S,1.))/(1.16+sq(p.x));
        rear+=field(vec3(p.x,rear-S,-1.))/(1.16+sq(p.x));
    }

    if(p.y>rear)c=back(p)*.28;
    float base=B-S*sqrt(max(0.,.112*.112-p.x*p.x));
    if(p.y<rear && p.y>base){
        vec3 top=c;
        float opacity=0.;
        float z=1.;
        bool air=field(vec3(p.x,p.y+S,z))<0.;
        for(int i=1;i<=160;i++){
            float b=1.-float(i)*.0125;
            if(p.y+S*b<base) b=(base-p.y)/S;
            bool nextAir=field(vec3(p.x,p.y+S*b,b))<0.;
            if(nextAir!=air){
                float l=b,h=z;
                for(int j=0;j<10;j++){
                    float m=(l+h)*.5;
                    if((field(vec3(p.x,p.y+S*m,m))<0.)==air)h=m;else l=m;
                }
                vec3 hit=vec3(p.x,p.y+S*h,h);
                if(!air){
                    c=mix(shade(hit,true),top,opacity);
                    break;
                }
                top=shade(hit,false);
                c=top;
                opacity=.23+.73*smoothstep(.02,.16,H-hit.y);
                air=nextAir;
            }
            z=b;
            if(p.y+S*b<=base+.000001)break;
        }
    }
    c+=vec3(.14,.24,.32)*exp(-abs(p.y-front)*340.);
    c+=vec3(.1,.17,.18)*exp(-abs(p.y-rear)*430.);
    // Small entrained air pockets follow inward spirals. Wrap below the lip.
    if(p.y>B-.04 && p.y<.73)
    for(int i=0;i<92;i++){
        float id=float(i),seed=hash(vec2(id,77.));
        float f=fract(seed+t/TAU);
        float d=.105*exp(2.59*f)-.07;
        float radius=sqrt(.024/d)-.077+(.046+.29*sq(hash(vec2(id,8.))))*(1.-.81*f);
        float a=TAU*hash(vec2(id,3.))+(4.25*2.59-TAU)*f;
        vec2 q=axis(d)+radius*vec2(cos(a),sin(a));
        vec2 delta=p-vec2(q.x,H-d-S*q.y);
        float size=.003+.008*pow(hash(vec2(id,11.)),4.);
        if(abs(delta.x)>size+px)continue;
        float dist=length(delta)/size;
        float alpha=min(1.,size/px)*(1.-smoothstep(1.-px/size,1.+px/size,dist))*smoothstep(.04,.21,f)*(1.-smoothstep(.93,.99,f))*smoothstep(-.04,.085,q.y)*smoothstep(.0,.035,field(vec3(q.x,H-d,q.y))*10.);
        vec3 bead=c*.54+vec3(.45,.73,.81)*gauss((dist-.8)*7.)+vec3(1.32)*gauss(length(delta/size-vec2(-.32,.39))*3.7);
        c=mix(c,bead,.83*alpha);
    }
    float tick=abs(fract((p.y+.01)*10.)-.5);
    float width=mod(floor((p.y+.01)*10.),5.)==0.?.095:.048;
    c*=1.-.64*(1.-smoothstep(.009,.024,tick))*(1.-smoothstep(width,width+.003,abs(p.x+.99+width)))*smoothstep(-.72,-.67,p.y)*(1.-smoothstep(.65,.71,p.y));
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
}
void main(){
    t=TAU*fract(uTime/3.);
    px=(uCamMode==1?.85:1.95)/min(uResolution.x,uResolution.y);
    vec2 p=gl_FragCoord.xy;
    vec3 c=.25*(render(p+vec2(.125,.375))+render(p-vec2(.125,.375))
              +render(p+vec2(.375,-.125))+render(p-vec2(.375,-.125)));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
